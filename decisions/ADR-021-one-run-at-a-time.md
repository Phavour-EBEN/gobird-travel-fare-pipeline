# ADR-021: Each run waits for its turn, backfills included

- **Status:** Accepted
- **Date:** 2026-12-31
- **Decision owner:** Phavour-EBEN, data engineer

## Context

The pipeline is limited to one run at a time (`max_active_runs=1`). When we rehearsed the change request, a backfill and a normal run still worked together. Airflow counts the runs of a backfill separately from the others, so each had its own limit.

The figures came out right that time. But both runs rebuild the same tables, so one could publish while the other is halfway through changing the data underneath. That would break the promise in ADR-018, that only tested figures are published.

## Decision

The first step of every run, `wait_for_turn`, takes the next number from the table `ops.run_turns`. It then waits until no run with a lower number is still running. It looks every 15 seconds and gives up after three hours.

If a run does not get its turn, it loads nothing, changes nothing, and an email is sent.

## Alternatives considered

### Alternative A: Two DAGs, one that loads and one that updates the figures

- **How it would work:** loading a file starts the second DAG. Its runs are never part of a backfill, so its limit of one always holds.
- **Why it is attractive:** backfilling a day would load 24 times but update the figures only a few times.
- **Why rejected:** the alerts and the state of a run would have to be rebuilt across two DAGs. That is a lot of change for something rare.

### Alternative B: An Airflow pool with one place

- **How it would work:** every task needs the one place, so two tasks never run together.
- **Why it is attractive:** it is a setting, not code.
- **Why rejected:** it limits tasks, not runs. A second run could still change the data between the rehearsal and the publishing of the first.

### Alternative C: Stop the hourly runs during a backfill

- **How it would work:** the person on call pauses the DAG first.
- **Why it is attractive:** nothing to build.
- **Why rejected:** pausing the DAG also stops its backfill, and it relies on someone remembering.

## Consequences

- **What this buys:** backfills, hourly runs and runs started by hand can be mixed safely.
- **What this costs:** a little code and one more small table. A backfill takes longer when normal runs fall in between.
- **What it costs the client if I am wrong:** a run that hangs holds up the ones behind it, so the figures would be late, not wrong. Each dbt step is stopped after 30 minutes, so this cannot last long.
- **What would make me revisit this:** backfills of many days becoming common, or runs taking so long that they queue up every hour.

## What this survives

- **A backfill and a normal run started together:** see `change_request.md`.
- **A run that never gets its turn:** tested in Airflow. No file was loaded and no dbt step started.
- **Eight runs arriving at the same moment:** tested ten times. Only one started each time.
- **An old run that is started again:** tested. It goes to the back of the queue.
- **Not covered:** clearing only a later step of an old run in Airflow, such as `publish_figures`. That skips `wait_for_turn`. Clear the whole run instead.
