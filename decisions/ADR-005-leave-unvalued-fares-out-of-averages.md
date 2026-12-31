# ADR-005: Leave dollar and negative fares out of averages but count them as bookings

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer. Rafiq still has to answer two questions.

## Context

In A, 150 fares are in dollars (finding F-04) and 95 are negative (finding F-05). Ignoring both lowers A's average fare by 0.57%. The files give no exchange rate and do not say what a negative fare means.

## Decision

We leave both groups out of the average fares, flag them, and still count them as bookings on their route. Dollar fares will be converted once GoBird supplies an official rate.

## Alternatives considered

### Alternative A: Convert dollars at an estimated rate

- **How it would work:** use about 122 taka per dollar, the rate suggested by comparing similar tickets.
- **Why it is attractive:** no fare is missing from the averages.
- **Why rejected:** the estimate is rough, with half the comparisons falling between 94 and 154. Waiting costs little: any rate from 110 to 130 moves A's average by 0.05% or less.

### Alternative B: Make negative fares positive

- **How it would work:** treat the minus sign as a typing mistake.
- **Why it is attractive:** the amounts are close to normal prices once the sign is ignored.
- **Why rejected:** they may be cancellations or refunds, and the file does not say.

### Alternative C: Remove these bookings from everything

- **How it would work:** drop them from the averages and the route counts.
- **Why it is attractive:** one rule for every figure.
- **Why rejected:** an unclear price does not mean there was no booking. Rafiq counts one row as one booking.

## Consequences

- **What this buys:** averages that contain only fares we can stand behind.
- **What this costs:** 245 fares are missing from A's averages.
- **What it costs the client if I am wrong:** very little in the averages. If the negatives are cancellations, route counts include up to 95 bookings that should not be there.
- **What would make me revisit this:** an official exchange rate, Rafiq's explanation of negative fares, or a rise in either group.

## What this survives

- **Different spellings of dollar:** tested with `USD`, `US$` and `usd`.
- **A currency other than taka or dollars:** the pipeline leaves the fare out of averages, like dollars, and warns. If more than 5% of a file has it, the figures stop (ADR-024). None has arrived yet.
