# ADR-020: Load a file that is smaller than usual, and send a warning

- **Status:** Accepted
- **Date:** 2026-12-31
- **Decision owner:** Phavour-EBEN, data engineer

## Context

Two things could go wrong without anyone being told:

- **A file that stops exactly at the end of a row.** No row looks broken, so it is not rejected (ADR-013). It loads, and the missing bookings are never mentioned.
- **A file with an unexpected name.** Only names starting with `fares_consolidator_a` or `fares_consolidator_b` and ending in `.csv` are picked up (ADR-014). Any other file is ignored. After 26 hours we would hear that the supplier is quiet, but not that a file is waiting.

We have only one file from each supplier, and both hold a history: A's covers 432 days with bookings, B's covers 13. We do not know how big a normal nightly file is.

## Decision

1. **A small file is loaded, and a warning is sent.** Small means fewer than half the usual number of rows. "Usual" is the middle value of that supplier's last seven loaded files.
2. **A file with an unexpected name is reported,** with the name it should have. It is not loaded.
3. Both use the alerts from ADR-019, so each is emailed once.

## Alternatives considered

### Alternative A: Reject a small file until someone confirms it

- **How it would work:** the file is treated like one with a broken row.
- **Why it is attractive:** an incomplete file never reaches the figures.
- **Why rejected:** a broken row proves that a file is damaged. A small file may only be a quiet day, and valid bookings would be held back for it.

### Alternative B: A fixed minimum number of rows for each supplier

- **How it would work:** for example, warn when A sends fewer than 100 rows.
- **Why it is attractive:** it is simple, and works from the first file.
- **Why rejected:** we do not know the right number, and it would be wrong as soon as files become hourly or ten times bigger. The middle of recent files adjusts by itself.

### Alternative C: Guess the supplier of a misnamed file from its columns

- **How it would work:** the two layouts differ, so the header shows who sent the file.
- **Why it is attractive:** nobody has to rename anything.
- **Why rejected:** any file left in the folder by mistake, such as an old copy, could be loaded.

## Consequences

- **What this buys:** a badly cut-off file and a misnamed file are both reported by an hourly run, instead of by nobody.
- **What this costs:** some false warnings. If nightly files hold only new bookings, the first two from each supplier will be reported as small, because they are compared with the history files. After a change from nightly to hourly files, up to four from each supplier will be.
- **What it costs the client if I am wrong:** a file that is missing less than half its rows gives no warning, and the figures would be missing those bookings.
- **What would make me revisit this:** a few weeks of real files. They would show how much the size really varies, and the limit could be tighter. A row count sent by the supplier with each file would be better than any guess.

## What this survives

Tested in Airflow with a separate copy of the database:

- **A's file cut to 20,000 rows:** it was loaded, and one email gave both numbers.
- **B's file under the name `consolidator_b_fares.csv`:** one email said how to rename it. After renaming, it was loaded and the problem was closed.
- **The alerts failing in the run that loaded the small file:** the next working run sent the warning, because the check looks back over a week.

Tested in the alerts' own tests: a single odd file does not change the usual size, the first file from a supplier is not compared, and a file changed in the last ten minutes is left alone because it may still be arriving.

- **Not covered:** a file that is much bigger than usual, or one with the right name and size but the wrong supplier's bookings.
