"""Raise the alarm when the pipeline itself has gone quiet (ADR-023).

Airflow sends the emails about problems it finds, but it cannot send one when it
is not running. This program runs in its own container. It looks every few
minutes at when a run last reached its end, and sends one email when that is too
long ago, or when the database cannot be reached. It sends another when all is
well again.
"""

import os
import smtplib
import time
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from email.message import EmailMessage
from pathlib import Path

import psycopg

LIMIT = timedelta(minutes=int(os.getenv("WATCHMAN_LIMIT_MINUTES", "120")))  # runs are hourly
LOOK_EVERY = timedelta(minutes=int(os.getenv("WATCHMAN_LOOK_EVERY_MINUTES", "5")))
GRACE = timedelta(minutes=int(os.getenv("WATCHMAN_GRACE_MINUTES", "10")))  # Airflow starts slowly
ALIVE = Path("/tmp/watchman_alive")  # its age tells Docker whether this program still works

AFTER = (
    "\n\nLook at this first: follow runbooks/pipeline-stopped.md in the project folder. It starts with"
    " 'docker compose ps', which shows what is not running."
    "\n\nYou get this email once. Another one follows when the pipeline works again."
)


@dataclass(frozen=True)
class Alarm:
    subject: str
    what: str
    effect: str


def last_finished() -> datetime | None:
    with psycopg.connect(
        host=os.environ["GOBIRD_DB_HOST"], port=os.environ["GOBIRD_DB_PORT"],
        dbname=os.environ["GOBIRD_DB_NAME"], user=os.environ["GOBIRD_DB_USER"],
        password=os.environ["GOBIRD_DB_PASSWORD"], connect_timeout=10,
    ) as conn:
        return conn.execute("SELECT max(finished_at) FROM ops.finished_runs").fetchone()[0]


def send(subject: str, body: str) -> None:
    message = EmailMessage()
    message["From"], message["To"] = os.environ["ALERT_FROM"], os.environ["ALERT_TO"]
    message["Subject"] = subject
    message.set_content(body)
    with smtplib.SMTP(os.environ["SMTP_HOST"], int(os.environ["SMTP_PORT"]), timeout=10) as mail:
        mail.send_message(message)


class Watchman:
    def __init__(self, last_finished=last_finished, send=send):
        self.last_finished, self.send = last_finished, send
        self.alarm: Alarm | None = None  # the alarm that people have been told about

    def find_alarm(self, now: datetime) -> Alarm | None:
        try:
            last = self.last_finished()
        except psycopg.Error as error:
            print(f"The database did not answer: {error}")
            return Alarm("The database cannot be reached",
                         "The watchman cannot reach the database, so the pipeline cannot work either.",
                         "Nothing. The figures are in this database, so they cannot be opened.")
        if last and now - last <= LIMIT:
            return None
        since = (f"No run has finished since {last.astimezone(UTC):%d %B %Y at %H:%M} UTC."
                 if last else "No run has ever finished.")
        return Alarm("The pipeline has stopped", f"{since} A run should finish every hour.",
                     "The last good figures. They are correct, but not up to date.")

    def look(self, now: datetime) -> None:
        """Look once. An email that cannot be sent is tried again at the next look."""
        found = self.find_alarm(now)
        try:
            if found and (not self.alarm or found.subject != self.alarm.subject):
                self.send(f"[GoBird] {found.subject}", f"What broke: {found.what}\n\nWhat Rafiq sees: {found.effect}{AFTER}")
            elif self.alarm and not found:
                self.send("[GoBird] The pipeline works again",
                          "A run has finished, so new figures are being prepared as usual."
                          " If that run found problems, they are in separate emails.")
        except (OSError, smtplib.SMTPException) as error:
            print(f"The email could not be sent: {error}")
            return
        if found != self.alarm:
            print(found.what if found else "All is well.")
        self.alarm = found


def main() -> None:
    print(f"Watching: an email follows when no run has finished for {LIMIT}.", flush=True)
    watchman = Watchman()
    ALIVE.touch()
    time.sleep(GRACE.total_seconds())
    while True:
        watchman.look(datetime.now(UTC))
        ALIVE.touch()
        time.sleep(LOOK_EVERY.total_seconds())


if __name__ == "__main__":
    main()
