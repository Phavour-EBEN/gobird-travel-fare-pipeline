# ADR-025: Use today's names in all figures, and keep the history of our lists

- **Status:** Accepted
- **Date:** 2026-12-31
- **Decision owner:** Phavour-EBEN, data engineer

## Context

We maintain four lists ourselves: airlines, airports, city spellings and holiday dates. When we change a line, the old value is overwritten in the database, and figures that Rafiq has already seen can change without an explanation.

The holiday dates are the most likely to change, because Rafiq has not confirmed them yet (ADR-017). In a test, moving Eid al-Fitr 2026 by two days lowered its average fare from 91,645 to 87,291 taka.

## Decision

All figures use the lists as they are today, for old bookings too. A dbt snapshot of each list keeps every earlier version, with the time it came into use and the time it was replaced. A line that we remove is recorded as removed.

The snapshots are in the `history` schema. They are updated in every run, in the same step that cleans and matches the bookings.

## Alternatives considered

### Alternative A: Show the name that was used when the booking was made

- **How it would work:** each booking is joined to the version of the list that was true on its booking date.
- **Why it is attractive:** old figures never change when a list changes.
- **Why rejected:** an airline that changes its name would appear twice, with two averages. Rafiq compares airlines to set prices, and it is still the same airline. For bookings made before the history starts, there would be no version to use.

### Alternative B: Rely on the history in Git

- **How it would work:** the lists are files in the repository, so every change is already recorded there, with its author.
- **Why it is attractive:** there is nothing to build.
- **Why rejected:** Git shows when a file was changed, not when the figures started to use it. Rafiq's analyst cannot compare it with the figures in a query. It is still useful for finding out who changed a line, and why.

### Alternative C: Snapshot only the airlines and airports

- **How it would work:** only the lists with names that appear in reports are kept.
- **Why it is attractive:** two tables fewer.
- **Why rejected:** holiday dates and city spellings change figures too, and each extra list is only a few lines of settings.

## Consequences

- **What this buys:** when a figure moves, we can see whether one of our own lists changed, what it said before, and since when.
- **What this costs:** four small tables, and a few seconds in each run. These are the only tables, apart from the pipeline's own records, that cannot be rebuilt from files. If the database is lost, only the history in Git remains.
- **What it costs the client if I am wrong:** if Rafiq needs a report exactly as it looked last year, today's names would differ from it. The history has what is needed to rebuild the old names.
- **What would make me revisit this:** a report that must show old names, or an airline code that is given to a different airline. All its old bookings would then get the new airline's name.

## What this survives

Tested with a separate copy of the database:

- **A run without any change:** no version was added.
- **An airline renamed:** the average fare table still had 12 airlines. The renamed one kept its 5,369 bookings and its average, under the new name, and the history had both names.
- **A holiday moved:** the season figures used the new dates, and the history had both.
- **A line removed and later put back:** all three steps were recorded.
- **`dbt build --full-refresh`,** which builds tables again from nothing: the history stayed.
- **The real data:** all figures are the same as before.

- **Not covered:** a change that is undone before the next hourly run is never seen. The history starts on 31 December 2026.
