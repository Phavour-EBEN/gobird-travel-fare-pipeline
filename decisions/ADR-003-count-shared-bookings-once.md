# ADR-003: Count a booking reported by both consolidators once, using A's total

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer. Rafiq still has to confirm it.

## Context

160 bookings in B match a booking in A on the details of the trip, under different IDs (finding F-02). Base fares match, but the totals never do. Rafiq wants one set of figures from both consolidators, showing which one each figure came from when they disagree.

## Decision

We link the two rows as a pair and keep both. Routes and combined averages count the pair once, using A's total. Each consolidator's own average keeps its own total.

## Alternatives considered

### Alternative A: Add the two files together

- **How it would work:** every row from both files counts.
- **Why it is attractive:** simple, and it follows Rafiq's definition of a booking.
- **Why rejected:** it overstates bookings by 4.13% in the 13 days both files cover, and changes which route looks busiest.

### Alternative B: Count once, using B's total

- **How it would work:** the same pairing, but FlyAsia's price is used.
- **Why it is attractive:** it would be right if GoBird actually bought these tickets through FlyAsia.
- **Why rejected:** nothing in the files shows which price was paid, and A's rows are more complete. B gives no cabin class for 78 of the 160.

### Alternative C: Count once, using the average of the two totals

- **How it would work:** the combined average uses the midpoint of the two prices.
- **Why it is attractive:** it favours neither consolidator.
- **Why rejected:** the result is a price that neither consolidator reported, so it cannot be traced to a file.

## Consequences

- **What this buys:** no double counting, and the disagreement stays visible.
- **What this costs:** a matching step that depends on trip details, because there is no shared ID.
- **What it costs the client if I am wrong:** if these are separate sales, 160 bookings are missing from combined figures. If B's price was the one paid, the combined averages are slightly off.
- **What would make me revisit this:** Rafiq's answer on whether they are the same sales and which price GoBird paid, or a shared booking reference.

## What this survives

- **Different date styles, rounding and missing values:** tested. All 160 pairs are one to one, including one with no destination in B.
- **Halves that arrive at different times:** tested in both orders. Every run compares all the bookings we hold, so a booking counts once from its first file, and switches to A's total when A's row arrives. Figures already reported can therefore change.
- **Two customers with identical trips and fares:** when a booking has more than one possible partner, the pipeline links none of them and warns, so a person can decide. Until then they may be counted twice. There are none today.
- **Not yet covered:** two separate sales, one from each consolidator, with the same trip and base fare. They would look like a pair and be counted once.
