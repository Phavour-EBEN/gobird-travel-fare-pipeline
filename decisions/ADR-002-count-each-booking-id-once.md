# ADR-002: Count each booking ID once per consolidator and keep the other rows visible

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer. Rafiq still has to confirm it.

## Context

220 booking IDs in A and 130 in B appear on two rows (finding F-01). Most pairs are identical, but 29 differ in some detail. Rafiq defines a booking as one row in a file, which would count these twice.

## Decision

We keep one row per consolidator and booking ID. We prefer the row with a known destination, then the one with more usable values, then the later line. Every other row is set aside with a reason, never deleted.

## Alternatives considered

### Alternative A: Count every row

- **How it would work:** follow Rafiq's definition literally.
- **Why it is attractive:** no rule to defend, and it matches his words.
- **Why rejected:** it counts the same booking ID twice, which always inflates route counts and moves Biman's average in B by 2.57%.

### Alternative B: Remove identical rows only

- **How it would work:** `SELECT DISTINCT` over the whole table.
- **Why it is attractive:** one short line of SQL.
- **Why rejected:** it misses the 29 pairs that differ and leaves no record of what was removed.

## Consequences

- **What this buys:** correct counts, the same row kept on every run, and a reason for every row set aside.
- **What this costs:** a rule to maintain, and a departure from Rafiq's wording.
- **What it costs the client if I am wrong:** 350 real bookings would be missing from the route counts. They could be restored by changing one rule.
- **What would make me revisit this:** Rafiq's answer, files with dates in their names (so "later" can mean "newer"), or a sharp rise in repeats.

## What this survives

- **Rerunning:** tested. Two runs of the analysis gave identical results.
- **Versions that disagree:** tested. Three conflicting pairs and one complementary pair are flagged for someone to check.
- **Not yet covered:** a correction arriving in a later file. "Later line" only compares rows within one file. ADR-012 adds the rule for this: the newest delivery wins first, and the rule above decides within one delivery.
