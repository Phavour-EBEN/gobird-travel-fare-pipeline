# ADR-001: Store both files unchanged, as text, identified by file and line

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer

## Context

Both files contain values a typed column would reject or misread, such as `BDT 4,301.53`, `TBA`, `31/02/2026` and dates in two styles. Rafiq wants every figure traceable to the raw file. Booking IDs repeat within a file, so they cannot identify a row. GoBird's contractor has proposed cleaning the files first and discarding rows that fail.

## Decision

We load every row unchanged into one raw table per consolidator, with every supplier column stored as text. Each row is identified by its file name and line number.

## Alternatives considered

### Alternative A: Clean before loading and discard bad rows

- **How it would work:** a script fixes or drops rows, and only clean ones reach the database.
- **Why it is attractive:** the database never holds bad data, and it is simple to explain.
- **Why rejected:** if a rule is wrong, the evidence is gone and the figure cannot be explained or corrected. Several of our rules still await Rafiq's confirmation.

### Alternative B: Load into typed columns, with booking ID as the key

- **How it would work:** dates and amounts are converted during loading, and the database rejects repeated IDs.
- **Why it is attractive:** problems appear at once, and later queries are simpler.
- **Why rejected:** one unreadable value would stop the load, a two-reading date could be converted wrongly without an error, and 350 repeated rows would be refused before anyone could examine them.

## Consequences

- **What this buys:** any figure can be traced to a file and line, and any cleaning rule can be changed and rerun.
- **What this costs:** more storage, and every later step must convert text itself.
- **What it costs the client if I am wrong:** little. Clean tables can always be rebuilt from raw.
- **What would make me revisit this:** raw storage becoming a problem as volume grows, which would call for a retention rule, not for discarding rows on arrival.

## What this survives

- **The same file loaded twice:** tested. The second load added no rows.
- **Unreadable values:** tested. Every stored value matches the source files.
- **Not yet covered:** the same file sent under a new name would load twice, and a corrected file sent under an old name would be ignored. ADR-012 decides how to close both gaps, and replaces the file name with the delivery in the row's identity.
