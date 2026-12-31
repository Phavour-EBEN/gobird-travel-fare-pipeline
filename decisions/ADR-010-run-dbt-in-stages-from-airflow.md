# ADR-010: Run dbt from Airflow as a few separate stages, and stop only for problems that make the figures wrong

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer

## Context

Airflow schedules the pipeline and dbt does the cleaning and the calculations. dbt is installed in its own environment, so Airflow can only start it as a command. We had to choose how much of dbt's work goes into each Airflow task, because a task is what fails, is retried and sends an alert.

The brief asks for an email when a task fails, when a dbt test fails and when a source is stale. Each email must say what broke, for which file or run, and what to look at first.

We also had to choose what happens when a check finds a problem. Stopping every time would leave Rafiq without new figures because of one new city spelling.

## Decision

Airflow runs dbt as one command per stage: source freshness, then cleaning and matching, then the figures. Each stage starts only if the one before it succeeded, and only one run of the pipeline is active at a time. A rejected file is the one exception: the stages go on with the other supplier's file (ADR-018).

Checks have two levels:

- **Stop:** the problem would make the figures wrong, such as a missing column or a booking counted twice. Later stages do not run, yesterday's figures stay in place, and an email is sent.
- **Warn:** the problem affects a few bookings and we can show it honestly, such as a city name we do not know. The booking is flagged and counted under "Unknown", the figures are published, and an email is sent.

## Alternatives considered

### Alternative A: One task that runs all of dbt

- **How it would work:** a single task runs `dbt build` for the whole project.
- **Why it is attractive:** it is the least to write, and dbt already runs its models in the right order.
- **Why rejected:** every problem appears as the same failed task, and a retry repeats all the work.

### Alternative B: One Airflow task per dbt model

- **How it would work:** an add-on called Cosmos reads the dbt project and creates a task for each model and its tests.
- **Why it is attractive:** Airflow shows exactly which model failed, and that model can be retried alone.
- **Why rejected:** it is not in the supplied image, so we would have to add and maintain it. It also starts dbt many times in each run. The alert can name the failed model by reading dbt's own results file.

### Alternative C: Stop the run for every failed check

- **How it would work:** any failed check, including an unknown name, blocks the figures.
- **Why it is attractive:** nothing imperfect is ever published.
- **Why rejected:** one new spelling would hold back every airline and route. ADR-008 already shows those bookings as "Unknown".

## Consequences

- **What this buys:** the failed stage tells the person on call where to look, a retry starts from that stage, and a small problem does not cost Rafiq a morning's figures.
- **What this costs:** we must write the code that reads dbt's results and sends the email. A dbt warning does not fail the task, so without that code nobody would hear about it.
- **What it costs the client if I am wrong:** a check set to warn that should have stopped would publish wrong figures. A check set to stop that should have warned would leave Rafiq with yesterday's figures.
- **What would make me revisit this:** dozens of models with several people working on them, or stages so slow that rerunning a whole one is a problem.

## What this survives

These are the cases it must pass:

- **A stage fails halfway:** later stages do not start, and a retry gives the same figures as a clean run.
- **A new city spelling arrives:** the figures are published, the booking is under "Unknown", and an email names the spelling. Tested in Airflow (ADR-019).
- **Two runs are started together:** the second waits for the first. Airflow's own limit does not cover backfills, so each run also waits for its turn (ADR-021).
- **A check that fails on the final figures themselves:** solved in ADR-018. The figures are built and tested in a separate schema first, so the last good ones stay in place.
- **Not yet decided:** how many unknown names in one file should turn the warning into a stop. A file full of them probably means that its layout has changed.
