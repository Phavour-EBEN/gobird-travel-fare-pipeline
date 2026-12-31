# ADR-028: Make every step safe to repeat

- **Status:** Accepted
- **Date:** 2026-12-31
- **Decision owner:** Phavour-EBEN, data engineer

## Context

Rafiq wants the same input to give the same output, always. A pipeline repeats its work often: a step fails and is tried again, a day is run again, or a supplier sends the same file twice. If repeating a step adds bookings or moves a figure, nobody can trust the result.

The word for "safe to repeat" is idempotent. Earlier records decided it step by step. This one states the rule for the whole pipeline.

## Decision

Every step that changes data must leave the same result whether it runs once or many times.

| Step | What makes it safe to repeat |
|---|---|
| Loading | A file is recognised by its contents, so the same contents load once. Its rows and its record are saved together, or not at all (ADR-012) |
| Cleaning and matching | The tables are built again from `raw` in each run, so nothing is left over from the run before |
| Daily fares | Each row has a key. A run replaces the rows that differ and leaves the others (ADR-015) |
| The other figures | Built again completely |
| History of our lists | A version is added only when a list has changed (ADR-025) |
| Alerts | Each problem is emailed once (ADR-019) |
| Two runs at once | The second waits for the first (ADR-021) |

## Alternatives considered

### Alternative A: Add the new rows in each run, and remove doubles at the end

- **How it would work:** every run adds what it finds, and a clean-up step deletes repeated bookings.
- **Why it is attractive:** loading is simple and fast.
- **Why rejected:** the figures are wrong until the clean-up has run. It could also not tell a file that was loaded twice from bookings that a supplier really repeated.

### Alternative B: Remember the time of the last run, and load only what is newer

- **How it would work:** the pipeline saves a time, and each run reads the files after it.
- **Why it is attractive:** it is common, and it never looks at old files.
- **Why rejected:** a file that arrives late with an old date is missed without an error. If a run fails after saving the time, its files are missed too.

### Alternative C: Repair by hand after a failure

- **How it would work:** a person checks what was saved, deletes the half-finished part, and starts again.
- **Why it is attractive:** nothing needs to be built.
- **Why rejected:** it depends on a tired person making no mistake at 6 a.m.

## Consequences

- **What this buys:** after a run is cut off, the answer is "run it again". Nobody has to work out what was half done.
- **What this costs:** each run cleans all bookings again, so runs become longer as the history grows.
- **What it costs the client if I am wrong:** a booking could count twice, and the averages and routes would be wrong. Tests in every run compare the figures with the bookings.
- **What would make me revisit this:** runs taking more than 30 minutes. The cleaning would then have to work only on what changed.

## What this survives

- **The same backfill run twice:** no figure changed (`change_request.md`).
- **The same bookings in 2 files or in 146:** the figures were identical.
- **A run stopped by force, while cleaning and while publishing:** it finished by itself after the restart. The file was loaded once, and no booking was lost or counted twice.
- **A new start from an empty database:** the figures were identical.
- **Not covered:** the order of the files. When two files have the same booking, the newest file is used. If all files were loaded again from nothing in another order, an older version of a booking could win. The loader sorts files by the time they were last changed, and copying them can change that time.
- **Not covered, on purpose:** a change in our own lists. The same files then give different figures (ADR-025).
