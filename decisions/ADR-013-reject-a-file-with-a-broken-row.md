# ADR-013: Reject the whole file when any row in it is broken

- **Status:** Accepted
- **Date:** 2026-12-29
- **Decision owner:** Phavour-EBEN, data engineer

## Context

A broken row is one that cannot be split into the supplier's columns, for example 2 values where there should be 16. Messy values, such as `Dacca`, `TBA` or a blank price, are not broken. They always load, and are dealt with later.

A row that is cut short often means the file did not finish arriving. If A's file stopped at line 30,000 of 61,367, only one row would look broken, but more than 31,000 bookings would be missing.

Rafiq has already lost trust in the figures because of wrong numbers.

## Decision

If any row is broken, we reject the whole file: none of its rows are loaded, and the ledger records the reason and the line. Late figures are better than wrong ones.

Rafiq keeps yesterday's figures and gets an email. The other supplier's file is still loaded into the raw tables.

## Alternatives considered

### Alternative A: Load the good rows and set the broken one aside

- **How it would work:** broken rows go to a separate table, the rest load as normal, and an email gives the number of broken rows.
- **Why it is attractive:** one bad row does not hold back 61,365 good bookings, and Rafiq gets figures that morning.
- **Why rejected:** half a file would load and look normal. The email would report one broken row when thousands of bookings are missing.

### Alternative B: Allow a small number of broken rows

- **How it would work:** load the file if fewer than a set number of rows are broken, and reject it otherwise.
- **Why it is attractive:** it tolerates a single bad row.
- **Why rejected:** a file cut off halfway has only one broken row, so it would pass.

## Consequences

- **What this buys:** a file with a cut-off row never reaches the figures, and there is no table of broken rows to look after.
- **What this costs:** one broken row delays the figures until someone gets a new copy of the file or repairs it.
- **What it costs the client if I am wrong:** Rafiq sets prices from figures that are a day old, and has been told so.
- **What would make me revisit this:** single broken rows becoming common in files that are otherwise complete. Neither file we have contains one.

## What this survives

- **A row that is cut short:** tested. The file is rejected with the line number, and no rows are loaded.
- **Missing or extra columns, an empty file, and text that cannot be read:** tested. Each is rejected with its own reason.
- **Not yet covered:** a file that stops exactly at the end of a row. No row looks broken, so it would load. The pipeline still needs a check that warns when a file is much smaller than usual.
- **The email:** tested in Airflow. It gives the file, the line and the reason, and is sent once (ADR-019).
