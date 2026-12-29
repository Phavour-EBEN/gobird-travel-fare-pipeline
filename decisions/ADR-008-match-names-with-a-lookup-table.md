# ADR-008: Match airline and city names with a fixed lookup table, and flag any name we do not know

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer

## Context

The two files write the same airline and city in many ways (finding F-08). There are 12 airlines under 51 printed names, and 38 routes under 534 printed labels. Some differences are only typing, such as `DHAKA` and `Dhaka`. Others are different names for one city, such as `Dacca` and `Dhaka`. A writes city names and B writes airport codes.

This decides which route comes first. Tidying the typing alone puts Dhaka to Doha at the top. Matching every name puts Dhaka to Riyadh there.

## Decision

- **Airlines** are grouped by airline code, with spaces removed and in capitals. Each code has one agreed display name.
- **Cities** are matched to an airport code through a lookup table kept in the repository as a CSV file (`dbt/seeds/city_names.csv`), so anyone can add a spelling without changing SQL. Capitals, spaces and punctuation are removed before looking up a name.
- **A name that is not in the table** is flagged and counted, and never matched by guesswork. Its bookings are shown as "Unknown" beside the routes until someone adds the name.
- **The printed names** stay unchanged in the raw tables.

## Alternatives considered

### Alternative A: Tidy the typing only

- **How it would work:** remove capitals, spaces and punctuation, then group by what is left.
- **Why it is attractive:** one line of code and no table to maintain.
- **Why rejected:** it leaves 150 labels for 38 routes and gives the wrong most popular route.

### Alternative B: Match similar spellings automatically

- **How it would work:** join names that differ by only a few letters.
- **Why it is attractive:** it copes with new typing mistakes without anyone's help.
- **Why rejected:** it cannot know that `Madras` is `Chennai` or that `KL` is `Kuala Lumpur`, and it could join two different cities without anyone noticing.

### Alternative C: Group airlines by name instead of code

- **How it would work:** clean the airline name column and use it as the key.
- **Why it is attractive:** names are easier to read than codes.
- **Why rejected:** B has no airline names, only codes. A's codes need only spaces and capitals fixed.

## Consequences

- **What this buys:** one line per airline and per route, and every match can be read and checked in one table.
- **What this costs:** someone must add a row when a new name appears.
- **What it costs the client if I am wrong:** one wrong row in the table would move all of that spelling's bookings to another route. It is corrected in one place, followed by a rebuild.
- **What would make me revisit this:** new names arriving so often that adding them by hand becomes a burden, or a third consolidator with its own codes.

## What this survives

- **Every name in both files:** tested. All of A's city names match. The only values in B that do not match are blank, `N/A` and `XXX`.
- **An airline code and name that disagree:** tested. No name in A appears under more than one code.
- **A new spelling:** tested by leaving `Dacca` out of the list. All 7,337 rows that use it were kept and flagged, and the check named the spelling, the supplier and the number of rows.
- **One spelling listed under two airports:** tested. The check reports it, and the build is set to stop there, because those bookings would be counted twice.
- **Not yet covered:** a city with two airports.
