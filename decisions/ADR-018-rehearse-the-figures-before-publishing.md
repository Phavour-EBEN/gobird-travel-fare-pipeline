# ADR-018: Test the figures in a separate place, and publish them only if they pass

- **Status:** Accepted
- **Date:** 2026-12-30
- **Decision owner:** Phavour-EBEN, data engineer

## Context

dbt builds a table first and tests it afterwards. If a test on a final table fails at 6:00, the wrong figures are already in place when Rafiq opens them at 8:00. ADR-010 left this problem open.

Two smaller questions also had to be settled to connect dbt to Airflow: when dbt should run, and what happens to the figures when one supplier's file is rejected.

## Decision

1. **Rehearse, then publish.** The final figures are built and tested in the `mart_rehearsal` schema. Only if every stop-level test passes are the same figures built in `mart`, which Rafiq's team reads.
2. **dbt runs every hour,** whether or not a new file arrived.
3. **A rejected file does not hold back the other supplier.** The figures are updated with the good files, and the run is still marked as failed.

## Alternatives considered

### Alternative A: Test after building, and warn

- **How it would work:** the figures are replaced, then tested, and an email is sent when a test fails.
- **Why it is attractive:** it is what dbt does by default, and each table is built once.
- **Why rejected:** Rafiq could use a wrong number before anyone reads the email.

### Alternative B: Copy the tested tables into place

- **How it would work:** the tables tested in `mart_rehearsal` are copied to `mart` in one step.
- **Why it is attractive:** all three figures change at the same moment.
- **Why rejected:** the copying would be our own code to maintain, and dbt's documentation would not show where Rafiq's tables come from. Building them again takes about 15 seconds.

### Alternative C: Run dbt only when a file was loaded

- **How it would work:** the pipeline keeps a note of the last delivery it published, and skips dbt when there is nothing newer.
- **Why it is attractive:** most hourly runs would finish in seconds.
- **Why rejected:** it is one more thing that can be wrong. Running every time also picks up a new city spelling or holiday date, and tries again after a failure.

### Alternative D: Hold the figures back until every supplier's file is good

- **How it would work:** a rejected file stops the later stages.
- **Why it is attractive:** the figures always cover both suppliers up to the same point.
- **Why rejected:** one supplier's broken file would stop all new figures until it is replaced, which could take days.

## Consequences

- **What this buys:** a figure that fails a test never reaches Rafiq's tables.
- **What this costs:** the final tables are built twice, and an hourly run usually takes one to three minutes.
- **What it costs the client if I am wrong:** after a rejected file, the combined figures miss that supplier's newest bookings until the file is replaced. The alert email says which file is missing (ADR-019).
- **What would make me revisit this:** Rafiq preferring no update to a partial one, or runs taking more than 30 minutes.

## What this survives

Tested in a separate copy of the database:

- **A final figure that is wrong:** the routes table was broken on purpose. The rehearsal failed with 57,119 bookings instead of 63,518, and `mart` kept its earlier figures. After the fix, the new figures were published.
- **A broken file from B and a good file from A:** tested in Airflow. A's booking reached the figures, and the run was marked as failed.
- **Not yet covered:** the three figures are published one after another, a few seconds apart. If publishing stops halfway, some are newer than others until the task tries again.
- **A file ten times bigger:** rehearsed. The whole run took 5 minutes 59 seconds (`change_request.md`).
