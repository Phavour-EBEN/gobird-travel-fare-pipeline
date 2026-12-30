# ADR-017: Group fares by travel date, with each holiday as its own period

- **Status:** Accepted
- **Date:** 2026-12-30
- **Decision owner:** Phavour-EBEN, data engineer. Rafiq still has to confirm the holiday dates.

## Context

Rafiq wants to know how fares move with the seasons, and calls Eid and the winter holidays his make-or-break weeks. A booking has two dates: when it was made and when the trip starts. The holidays do not follow calendar months, and Eid moves every year.

The average fare also changes when people fly to different places. 28% of the trips booked for December 2026 are within Bangladesh, against about 42% in a typical month, so its average looks high even though prices are not.

## Decision

- Each fare belongs to the period in which the trip **starts**.
- Each holiday has one row, and the other days of each month have one row. The holiday dates are kept in a small file, `dbt/seeds/holiday_periods.csv`.
- Beside the average fare, the table shows how far fares are above or below the usual one: the average on normal days for the same route and cabin.
- A period is marked incomplete when our files do not cover all the time in which its trips could be booked.

## Alternatives considered

### Alternative A: Group by booking date

- **How it would work:** a fare belongs to the month in which the booking was made.
- **Why it is attractive:** every booking has a booking date, but 885 have no settled travel date.
- **Why rejected:** an Eid trip booked in January would raise January's fares and hide the Eid price.

### Alternative B: Show calendar months only

- **How it would work:** one row for each month, with no list of holidays to maintain.
- **Why it is attractive:** it is simpler, and nobody has to add new dates.
- **Why rejected:** it mixes holidays with normal days. The winter holidays would be split between December and January, and neither month would show the real rise.

### Alternative C: Let the pipeline find the holidays from high fares

- **How it would work:** any run of days with high fares is treated as a season.
- **Why it is attractive:** it would adjust to each year's dates by itself.
- **Why rejected:** a pricing mistake would become a "holiday", and a holiday without a price rise would disappear. Winter 2026-27 looks like that so far.

## Consequences

- **What this buys:** Rafiq sees each holiday's price rise in one row: 78% for winter 2025-26, 82% for Eid al-Fitr 2026 and 82% for Eid al-Adha 2026.
- **What this costs:** someone must add each new Eid to the file.
- **What it costs the client if I am wrong:** if the holiday dates are too narrow, some high fares count as normal days, and the rise looks smaller than it is.
- **What would make me revisit this:** Rafiq giving GoBird's own holiday dates.

## What this survives

- **A missing holiday in the list:** the pipeline warns when trips are booked beyond the last holiday listed. It cannot notice a gap in the middle of the list.
- **Two holidays that overlap:** the run stops, because those trips would be counted twice.
- **No settled travel date:** tested. The 885 bookings appear under "Unknown".
- **A fare with no cabin or destination:** tested. It counts in the average, but not in the comparison.
- **Not yet covered:** fares also rise in the days just before and after each holiday. Those days count as normal, which makes usual fares look slightly higher than they are.
