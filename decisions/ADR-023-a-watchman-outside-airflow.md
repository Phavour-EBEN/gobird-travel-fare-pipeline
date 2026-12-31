# ADR-023: A small program outside Airflow raises the alarm when the pipeline stops

- **Status:** Accepted
- **Date:** 2026-12-31
- **Decision owner:** Phavour-EBEN, data engineer

## Context

In an incident drill we stopped Airflow in the middle of a run. The data recovered by itself once Airflow was started again, but no email was sent. All our alerts come from Airflow, so when it is not running, the silence looks the same as "no problems". The night before, everything had been switched off for nine hours, and we only noticed by chance.

## Decision

Every run writes down when it reached its end and had reported its problems, in the table `ops.finished_runs`. A small program, the watchman, runs in its own container and looks at that table every five minutes. It sends one email when no run has finished for two hours, or when the database cannot be reached, and another when all is well again.

- **Two hours** is one missed hourly run, plus time for a slow one.
- **A run that failed but reported its problems counts as finished.** Those problems already have their own emails.
- After it starts, the watchman waits ten minutes before its first look, because Airflow is slow to start.

Rafiq can also see the age of the figures, in `mart.how_up_to_date`. It says for each supplier whether the figures are up to date. It is a view, so the age is worked out when someone opens it, and is right even when nothing is running but the database.

## Alternatives considered

### Alternative A: Let Airflow watch itself

- **How it would work:** Airflow has settings and callbacks for runs that take too long.
- **Why it is attractive:** nothing new to run.
- **Why rejected:** it cannot send anything while it is stopped, which is the case we need.

### Alternative B: An outside monitoring service

- **How it would work:** the pipeline reports to a service on the internet, which raises the alarm when the reports stop.
- **Why it is attractive:** it also notices when the whole computer is off.
- **Why rejected:** the brief allows alerts only through Mailpit, and nothing may leave the machine.

### Alternative C: Only show Rafiq how old the figures are

- **How it would work:** a small table next to the figures gives the time of the last update.
- **Why it is attractive:** it works whatever has failed.
- **Why rejected as the only answer:** it relies on Rafiq looking at it. We use it as well.

## Consequences

- **What this buys:** a stopped pipeline is reported within about two hours. The run at 06:00 can fail and the team still knows shortly after 07:00.
- **What this costs:** one more small container and table.
- **What it costs the client if I am wrong:** if the watchman stops too, we are back to silence. Docker starts it again when it crashes, and `docker compose ps` shows whether it is healthy.
- **What would make me revisit this:** moving to a real server, where a service outside the computer should do this job.

## What this survives

- **Airflow stopped by force:** tested with a limit of three minutes. The email came three minutes after the last run, while Airflow was down. A second email followed when a run had finished again.
- **A database that does not answer:** tested by giving the watchman a wrong address. One email was sent.
- **Figures that are getting old:** tested. A run that was stopped by a check does not make the figures look new, and a rejected file does not count as a new one.
- **Not covered:** the whole computer or Docker being off, and the mail server being down. An email that could not be sent is tried again every five minutes.
