# ADR-015: Store daily totals, and update only the days whose figures changed

- **Status:** Accepted
- **Date:** 2026-12-30
- **Decision owner:** Phavour-EBEN, data engineer

## Context

The average fare by airline is built from a daily table, with one row per booking day and airline. The pipeline runs every hour, and volume may grow ten times. Most runs change only a few days, so replacing the whole table every time is unnecessary.

The danger is missing a day that did change. An old day can change for three reasons: a file arrives late, a newer file corrects a booking (ADR-012), or Consolidator A's row arrives after B's and its fare is used instead (ADR-003).

## Decision

The daily table stores the total of the fares and the number of fares, not the average. Each run works out every day again, compares it with the saved row, and saves only the rows that differ. The row is identified by its booking day and airline together (`unique_key`).

**How far back each run looks:** all the way. There is no cut-off, so no late file can be too late.

## Alternatives considered

### Alternative A: Refresh the last few days

- **How it would work:** every run replaces a fixed number of booking days, such as the last 7.
- **Why it is attractive:** it is the usual method, and it reads less data as history grows.
- **Why rejected:** anything older than the window is missed without an error. The two files give no evidence of how late a file can be, so any number would be a guess.

### Alternative B: Replace the whole table every run

- **How it would work:** the table is deleted and built again each time.
- **Why it is attractive:** it is the simplest, and it is always right.
- **Why rejected:** every row looks new after every run, so nobody can see which figures changed.

### Alternative C: Store the daily average

- **How it would work:** each row holds that day's average fare.
- **Why it is attractive:** it is the number Rafiq asked for, ready to read.
- **Why rejected:** averages cannot be combined. Averaging the daily averages gives Malaysia Airlines 52,782 taka, and the correct figure is 54,262.

## Consequences

- **What this buys:** late files and corrections reach their own day, however old. `updated_at` shows when each figure last changed.
- **What this costs:** each run still reads every booking. This saves writing, not reading, and the cleaning steps before it are still rebuilt in full.
- **What it costs the client if I am wrong:** runs get slower as history grows. The figures would still be right.
- **What would make me revisit this:** the daily step taking more than a minute, or a rule for how late a supplier's file may be.

## What this survives

Tested with real runs in a separate copy of the database:

- **Nothing new arrives:** no rows change.
- **A late file:** a booking made on 25 December 2025 changed only that day's row for its airline.
- **A corrected fare, and a booking moved to another day:** only the affected rows changed. The row left without bookings was removed.
- **The same files again:** no rows change.
- **Updated or rebuilt:** after all of these, the table matched one rebuilt from nothing.
- **Ten times the bookings:** working out and comparing 636,770 bookings took about 1 second, spread over the same days as today.
- **Not yet covered:** a new column. The run stops, and the table has to be rebuilt once with `dbt run --full-refresh --select airline_fares_by_day`.
