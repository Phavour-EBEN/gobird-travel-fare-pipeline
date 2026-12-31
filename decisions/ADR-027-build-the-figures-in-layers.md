# ADR-027: Build the figures in layers, and let each layer do one job

- **Status:** Accepted
- **Date:** 2026-12-31
- **Decision owner:** Phavour-EBEN, data engineer

## Context

A figure starts as two messy files and ends as one clean number. When Rafiq asks why a number is what it is, someone must be able to find the step that decided it. Rafiq's senior analyst reads SQL and should be able to follow each step.

We have worked this way since the first model. This record brings together what ADR-001, ADR-011 and ADR-018 decided in parts.

## Decision

Every figure passes through four layers. Each layer reads only from the layers before it, and has one job:

| Layer | Its job | What is not allowed there |
|---|---|---|
| `raw` | Keep every row exactly as the supplier sent it (ADR-001) | Changing a value |
| `staging` | Translate each supplier's way of writing into one shape (ADR-011) | Removing a row, or deciding what a booking means |
| `intermediate` | Decide: repeated bookings, unclear dates, missing values, which fare to use | A rule for only one supplier, unless its files prove the need |
| `mart` | Work out Rafiq's figures | Cleaning |

Three more schemas stand beside them: `reference` holds our own lists, `history` holds their earlier versions (ADR-025), and `ops` holds the pipeline's records of its own runs and problems. New figures are first built in `mart_rehearsal` (ADR-018).

## Alternatives considered

### Alternative A: One query from the raw files to each figure

- **How it would work:** each of the three figures has its own query that cleans and counts.
- **Why it is attractive:** there are only three queries, and nothing in between.
- **Why rejected:** each query would need its own copy of the cleaning rules. The copies would drift apart, and two figures from the same file could disagree. That is the problem Rafiq already has.

### Alternative B: Raw, staging and mart only

- **How it would work:** staging also settles dates, repeated bookings and gaps.
- **Why it is attractive:** one layer fewer, and it is the layout that the project started with.
- **Why rejected:** some decisions need both suppliers together, such as finding a booking that both sent. Staging handles one supplier at a time.

## Consequences

- **What this buys:** each rule is in one place, and every figure uses the same cleaned bookings. A wrong rule can be corrected and run again from `raw`.
- **What this costs:** more tables, and more names to learn. The documentation page shows how they connect (ADR-026).
- **What it costs the client if I am wrong:** little. The layers can be rearranged and rebuilt from `raw` at any time.
- **What would make me revisit this:** run times that become too long because every layer is rebuilt in each run.

## What this survives

- **Losing everything after `raw`:** we built all layers from a fresh copy of the repository in an empty database. All figures were identical to the real ones, and it took less than a minute and a half.
- **A wrong rule:** in the hourly rehearsal, 18 bookings lost their booking date. One model was changed and run again, and no file had to be loaded again (ADR-004).
- **Not covered:** nothing technical stops somebody from putting a rule in the wrong layer. That has to be checked when a change is reviewed.
