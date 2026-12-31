# ADR-024: Stop the figures when too much of a file cannot be understood

- **Status:** Accepted
- **Date:** 2026-12-31
- **Decision owner:** Phavour-EBEN, data engineer

## Context

In an incident drill, consolidator B kept all its column names but wrote its dates as `2026/09/12` instead of `2026-09-12`. We could not read any of them. The file was loaded, every test passed, and the figures were published with 150 bookings that had no date. The only email was about the small size of the file.

A value that we cannot read becomes empty, so that one bad row does not stop everything. Nobody was counting how often that happened. ADR-010 had left the same question open for unknown names.

## Decision

A dbt test, `file_values_are_understood`, looks at 13 columns of each file: the three dates, airline, both cities, cabin, passengers, the four amounts and the currency. If more than 5% of the written values in one column cannot be understood, nothing new is published. Rafiq keeps the last good figures, and an email names the file, the column and one example.

- **Below that limit,** we get a warning and the figures are published.
- **In a small file,** one or two odd values only give a warning, unless they are all that the file has in that column. Otherwise one odd date in an hourly file of six bookings would stop the figures.
- **Blanks and known ways of writing "not given",** such as `TBA` or `N/A`, do not count as unreadable.
- **Only the rows we count are checked,** so a corrected file clears the problem.

In the real files, the worst column is A's travel date: 8 of 61,115 values (0.01%), all of them `31/02/2026`. Every other column has none. The limit is far above that, and far below a changed layout, which usually affects a whole column.

## Alternatives considered

### Alternative A: Send a warning only

- **How it would work:** the figures are published and an email is sent.
- **Why it is attractive:** the other supplier's figures are never held back.
- **Why rejected:** Rafiq could use the wrong figures before anyone reads the email. We already chose late figures over wrong ones (ADR-013).

### Alternative B: Reject the file in the loader

- **How it would work:** the loader reads every value and refuses the file.
- **Why it is attractive:** the bad rows never reach the database, and the other supplier's figures are still published.
- **Why rejected:** the rules for reading dates and names would exist twice, in Python and in dbt, and could drift apart. A new city name would also block a file that is otherwise fine.

### Alternative C: Teach the pipeline every way to write a date

- **How it would work:** we add `2026/09/12` and any other format we can think of.
- **Why it is attractive:** this file would simply have worked.
- **Why rejected:** we cannot guess every change, and it does not help with names, cabins or currencies. We add a format when a supplier confirms it.

## Consequences

- **What this buys:** a supplier's silent change does not reach Rafiq, and the email says what changed.
- **What this costs:** both suppliers' figures wait until the file is corrected or withdrawn, or until we teach the pipeline the new layout. The runbook explains all three. One event can also send two emails: the stop, and the usual warning that lists the values.
- **What it costs the client if I am wrong:** a supplier that starts selling several new cities at once could stop the figures, although nothing is wrong. Adding the names solves it.
- **What would make me revisit this:** a mistaken stop, or a changed file that passes.

## What this survives

Tested in Airflow with a separate copy of the database:

- **150 bookings with changed dates:** stopped. The published figures did not change.
- **A corrected file:** the next run published the new figures, with the bad file still in the folder.
- **Currency written as `Tk` instead of `BDT`:** stopped. Without this check, all of the file's fares would have been left out of the averages, with only a warning.
- **An hourly-sized file with two bookings and changed dates:** stopped.
- **No corrected file:** both files were withdrawn with `plugins/withdraw_file.py`, and the next run was green.
- **The real data:** both files pass.

- **Not covered:** a value that can still be read but now means something else. If B wrote `05/06/2026` for 6 May instead of 5 June, we would read the wrong date. A column that is suddenly blank is not covered either.
