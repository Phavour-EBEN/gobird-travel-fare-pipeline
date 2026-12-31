"""Tests for the watchman, covering the cases in ADR-023.

They need no database and send no email. Run them together with the loader's
tests, using the command in test_fare_loader.py.
"""

import contextlib
import io
import sys
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path

import psycopg

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "watchman"))

from watchman import Watchman  # noqa: E402

START = datetime(2026, 9, 5, 6, 0, tzinfo=UTC)


class WatchmanTest(unittest.TestCase):
    def setUp(self):
        self.last, self.down, self.mail_down, self.sent = START, False, False, []
        self.watchman = Watchman(self.answer, self.send)

    def answer(self):
        if self.down:
            raise psycopg.OperationalError("connection refused")
        return self.last

    def send(self, subject, body):
        if self.mail_down:
            raise OSError("the mail server is down")
        self.sent.append((subject, body))

    def look(self, hours):
        """Look this many hours after the start, and return the subjects sent."""
        self.sent = []
        with contextlib.redirect_stdout(io.StringIO()):
            self.watchman.look(START + timedelta(hours=hours))
        return [subject for subject, _ in self.sent]

    def test_hourly_runs_send_nothing(self):
        for hour in range(5):
            self.last = START + timedelta(hours=hour)
            self.assertEqual(self.look(hour + 1), [])

    def test_a_pipeline_that_stops_is_reported_once_and_so_is_its_return(self):
        self.assertEqual(self.look(1.9), [])
        self.assertEqual(self.look(2.1), ["[GoBird] The pipeline has stopped"])
        self.assertIn("05 September 2026 at 06:00", self.sent[0][1])
        self.assertIn("runbooks/pipeline-stopped.md", self.sent[0][1])
        self.assertEqual(self.look(9), [])
        self.last = START + timedelta(hours=10)
        self.assertEqual(self.look(10.1), ["[GoBird] The pipeline works again"])
        self.assertEqual(self.look(10.2), [])
        self.assertEqual(self.look(13), ["[GoBird] The pipeline has stopped"])

    def test_a_database_that_does_not_answer_is_reported(self):
        self.down = True
        self.assertEqual(self.look(0.5), ["[GoBird] The database cannot be reached"])
        self.assertIn("cannot be opened", self.sent[0][1])
        self.assertEqual(self.look(0.6), [])
        self.down = False
        self.assertEqual(self.look(0.7), ["[GoBird] The pipeline works again"])

    def test_an_email_that_cannot_be_sent_is_tried_again(self):
        self.mail_down = True
        self.assertEqual(self.look(3), [])
        self.mail_down = False
        self.assertEqual(self.look(3.1), ["[GoBird] The pipeline has stopped"])

    def test_a_pipeline_that_never_ran_is_reported(self):
        self.last = None
        self.assertEqual(self.look(0), ["[GoBird] The pipeline has stopped"])


if __name__ == "__main__":
    unittest.main()
