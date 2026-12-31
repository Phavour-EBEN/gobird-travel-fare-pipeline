# ADR-011: Translate each supplier's file separately, then apply one set of shared rules

- **Status:** Accepted
- **Date:** 2026-12-29
- **Decision owner:** Phavour-EBEN, data engineer

## Context

The two consolidators send the same information in different shapes. A calls the total `total_fare` and writes `10284.01`. B calls it `grand_total` and writes `BDT 48,875.25`. A writes city names and B writes airport codes. Rafiq needs one set of figures from both, and another consolidator may be added later.

ADR-001 keeps the raw tables exactly as each supplier sent them, so the translation has to happen after loading.

## Decision

Each supplier gets its own staging model, which turns its raw table into one agreed set of columns. The results are stacked into one table, and every business rule is applied once, after that.

- **Staging handles how a supplier writes things:** column names, currency text and commas, cabin codes, the ways it writes "blank" (including B's base fare of `0`), and the possible readings of each date. It also marks dates whose separator proves the reading, because that clue differs by supplier.
- **The shared models handle what a booking means to GoBird:** repeated booking IDs, bookings in both files, choosing between two possible dates, matching names, filling gaps, and which fare to trust.

Every row keeps its supplier, file name and line number.

## Alternatives considered

### Alternative A: Translate while loading

- **How it would work:** the loading code renames and cleans the columns, and saves both files into one raw table.
- **Why it is attractive:** there is one table from the start, and the later SQL is shorter.
- **Why rejected:** a translation mistake would be saved as if the supplier had sent it, which goes against ADR-001.

### Alternative B: One model that handles both suppliers

- **How it would work:** a single query reads both raw tables, with a condition wherever they differ.
- **Why it is attractive:** it has the fewest files, and all the logic is in one place.
- **Why rejected:** every new supplier adds conditions throughout the query, and a change for one could break another.

### Alternative C: Keep the column mappings in a table

- **How it would work:** a table lists which column of each supplier means what, and one general model reads it.
- **Why it is attractive:** a new supplier could be added without new SQL.
- **Why rejected:** the suppliers differ in how they write values, not only in column names, so SQL would still be needed. It is too much machinery for two suppliers.

## Consequences

- **What this buys:** a layout change at one supplier is fixed in one file. A third supplier needs its own raw table and staging model, and the shared rules should need little or no change.
- **What this costs:** the staging models must produce the same columns with the same types, and a check has to enforce it.
- **What it costs the client if I am wrong:** a rule put in one supplier's staging model by mistake would treat the two suppliers' bookings differently, and their averages could not be compared fairly.
- **What would make me revisit this:** many more suppliers, enough that writing a model for each becomes a burden.

## What this survives

- **One fare rule for both suppliers:** tested. The rule uses the printed total, and uses base + taxes + fees when the total is blank or more than 2 taka away from them. It gives the same fare as the diagnosis for every booking: 63,271 priced bookings with an average of 54,817.58 taka.
- **B's rounding:** tested. 1,232 of B's bookings have small gaps between total and parts, and the 2 taka allowance leaves all of them on the printed total.
- **B's date limits:** tested. The diagnosis used fixed limits (24 August and 5 September 2026) when settling dates. The pipeline works them out from each file instead, and settles every date the same way (ADR-004).
- **A supplier that changes its layout:** tested in a drill. The file is rejected, or the figures stop (ADR-024).
- **Not yet covered:** a third supplier.
