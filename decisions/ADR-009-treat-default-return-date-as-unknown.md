# ADR-009: Treat a return date of 1 June 2025 as unknown, and keep the booking

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer

## Context

In A, 55 bookings have a return date before their departure (finding F-09). All 55 returns are the same day, 1 June 2025, which is before the first trip in the file. It looks like a value the consolidator's system fills in when no return date is given, but the consolidator has not confirmed this.

None of the three requested figures uses the return date. The fares and routes of these bookings look normal.

## Decision

- A return date of 1 June 2025 is treated as unknown and flagged. The booking, its fare and its route are kept.
- It is not treated as one-way. A blank return date means one-way, while this one means we do not know.
- Any other return before departure is flagged for someone to look at. There are none today.
- The printed date stays unchanged in the raw table.

## Alternatives considered

### Alternative A: Swap the two dates

- **How it would work:** assume departure and return were entered the wrong way round.
- **Why it is attractive:** it is the usual cause of a return before departure, and it leaves no gaps.
- **Why rejected:** 55 different trips would all start on 1 June 2025, before they were booked.

### Alternative B: Delete the bookings

- **How it would work:** leave out any row with impossible dates.
- **Why it is attractive:** simple, and nothing doubtful reaches the figures.
- **Why rejected:** it removes 55 sales from the route counts and averages because of a column those figures do not use.

### Alternative C: Treat them as one-way trips

- **How it would work:** replace the date with a blank.
- **Why it is attractive:** it needs no extra flag.
- **Why rejected:** it states something the file does not say, and would hide the problem from the consolidator.

## Consequences

- **What this buys:** 55 sales stay in the figures, and a false date cannot reach any later figure on trip length.
- **What this costs:** one more flag, and a date written into the rules.
- **What it costs the client if I am wrong:** nothing in the three requested figures.
- **What would make me revisit this:** the consolidator explaining the date, or a different default date appearing.

## What this survives

- **The same date in different formats:** tested. It is written in four ways, including `06/01/2025` and `01/06/2025`, and all are caught.
- **Real returns caught by mistake:** tested. None of the 55 could have returned on that date.
- **A different default date:** any return before departure is flagged and left empty, whatever the date.
- **Not covered:** a default date that falls after departure. It would look like a normal return.
