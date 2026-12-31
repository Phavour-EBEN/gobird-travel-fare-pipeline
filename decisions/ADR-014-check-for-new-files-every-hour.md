# ADR-014: Check for new files every hour, and load any file we have not seen

- **Status:** Accepted
- **Date:** 2026-12-29
- **Decision owner:** Phavour-EBEN, data engineer

## Context

Both suppliers deliver nightly today. Rafiq has said the files may become hourly, and wants to know now if anything would need rebuilding. Files can also arrive late, or be sent again with corrections.

The file names we have contain no date, so a run cannot ask for "the file for 5 September".

## Decision

The pipeline runs every hour. Each run loads every file in the drop folder that has not been dealt with, oldest first, whatever date it belongs to. The schedule does not have to change when the files become hourly.

- **A file still arriving:** we load it only after its contents have stayed the same for 10 seconds.
- **A rejected file:** the task fails at once, because the file will be the same in a minute.
- **Any other error:** the task retries three times, because waiting may fix it.
- **No new file:** this is not an error. The freshness check will report a supplier that has gone quiet.

Each supplier has its own task, so a bad file from one does not stop the other from loading.

## Alternatives considered

### Alternative A: Run once a night

- **How it would work:** one run after the files usually arrive.
- **Why it is attractive:** it matches today's deliveries, and there is only one run a day to look at.
- **Why rejected:** the schedule would have to change when files become hourly, and a corrected file sent in the morning would wait until the next night.

### Alternative B: Start a run when a file appears

- **How it would work:** a task watches the folder all the time and starts the pipeline as soon as a file arrives.
- **Why it is attractive:** new files are loaded within seconds.
- **Why rejected:** Rafiq needs the figures by morning, not within seconds. It is another part that can fail without anyone noticing.

### Alternative C: Load only the file that belongs to each run's date

- **How it would work:** the run for 5 September loads the file named for 5 September.
- **Why it is attractive:** each run has exactly one job, and running it again is easy to reason about.
- **Why rejected:** the file names have no date.

## Consequences

- **What this buys:** nightly, hourly, late and corrected files all follow the same path, and a file is picked up at the next hourly run.
- **What this costs:** 24 runs a day, most of which find nothing. Each run also reads every file in the folder, so old files will have to be moved to an archive in time.
- **What it costs the client if I am wrong:** little. Running too often wastes a few seconds, because looking again at a loaded file adds nothing.
- **What would make me revisit this:** Rafiq needing figures within minutes, or suppliers putting dates in their file names.

## What this survives

- **A run with nothing new:** tested in Airflow. Both tasks succeed in under three seconds, and no rows or ledger entries are added.
- **A broken file from one supplier:** tested in Airflow. B's task failed on its first attempt with the line number, and A's task succeeded.
- **A file still arriving:** tested in the loader's own tests. It waits, then loads the complete file. If the file never stops changing, it gives up and loads nothing.
- **Hourly files:** rehearsed with 144 files that we made from the original two (`change_request.md`).
- **Not yet tested:** a dropped database connection during a real run.
- **A file with an unexpected name:** only names starting with `fares_consolidator_a` or `fares_consolidator_b` are picked up. Any other file is reported by email (ADR-020).
- **A rejected file left in the folder:** it is tried, and fails, every hour until someone replaces or removes it. It is emailed only once (ADR-019).
- **A dbt stage that fails:** it is tried again at the next hourly run, because the dbt stages run every hour, with or without a new file (ADR-018).
