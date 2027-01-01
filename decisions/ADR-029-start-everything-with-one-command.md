# ADR-029: Start everything with one command

- **Status:** Accepted
- **Date:** 2027-01-01
- **Decision owner:** Phavour-EBEN, data engineer

## Context

To start the pipeline on a new computer, a person had to follow about eight steps in the README. Some are easy to get wrong: making a valid key, creating our tables, and switching the pipeline on in Airflow, which keeps new pipelines off. If the last one is forgotten, nothing fails. The figures simply never appear.

GoBird's IT team will have to do this when the pipeline moves to their server.

## Decision

`bash scripts/start.sh` does the whole setup. The person only installs Docker and puts the two supplier files in `data/`.

The script finishes when the first figures are published, not when the services have started. It then shows the average fare and the top route, so the person can see that it worked.

It can be run again at any time. It never changes an existing `.env` and never deletes data.

## Alternatives considered

### Alternative A: Keep the steps in the README

- **How it would work:** the person copies each command.
- **Why it is attractive:** nothing to maintain, and the person sees what each step does.
- **Why rejected:** every step is a chance to make a mistake. The steps stay in the README for anyone who wants to do them by hand.

### Alternative B: Let Docker do it all

- **How it would work:** `docker compose up` also creates the tables, and new pipelines start switched on.
- **Why it is attractive:** one standard command, and no script.
- **Why rejected:** Docker cannot make the passwords or check that the supplier files are there. Every future pipeline would also start by itself, before anyone had looked at it.

## Consequences

- **What this buys:** a new computer shows the figures after one command, with its own random passwords.
- **What this costs:** one more script to keep in step with the setup.
- **What it costs the client if I am wrong:** a start that fails with a message. Figures that exist are not changed by the script itself, only by the normal run that it asks for.
- **What would make me revisit this:** GoBird's IT team using its own tool to install software.

## What this survives

- **A new start:** from a fresh copy of the repository and an empty database, the script took 6 minutes 16 seconds, and all figures were identical to the real ones. Running it again changed nothing.
- **Missing files, or Docker switched off:** it stops at once and says what to do.
- **A lost `.env`:** the database only opens with the password it was made with. If a database is there and `.env` is not, the script stops instead of making a new password.
- **Not covered:** a computer where another program already uses port 5432, 8080 or 8025. Docker's message names the port, and it can be changed in `.env`.
