# ADR-006: Use base fare, taxes and fees when the printed total disagrees with them

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer. Rafiq still has to answer one question.

## Context

In 340 of A's bookings, the printed total does not equal base fare + taxes + fees (finding F-06). In every case it is exactly the base fare multiplied by 0.75, 0.90, 1.15 or 1.30. In 168 of them, the total is lower than the base fare alone.

## Decision

For these bookings, the fare is base + taxes + fees. We keep the printed total beside it and flag the booking.

## Alternatives considered

### Alternative A: Trust the printed total

- **How it would work:** use the total for every booking.
- **Why it is attractive:** it is the consolidator's own figure, and may be what the customer paid.
- **Why rejected:** the taxes and fees appear never to have been added. The parts look normal: taxes are the same share of the base fare as in every other booking.

### Alternative B: Leave these bookings out of the averages

- **How it would work:** treat them like the dollar and negative fares in ADR-005.
- **Why it is attractive:** it avoids choosing between two figures, and gives the same overall average (54,457).
- **Why rejected:** the file already contains everything needed to work out the fare, so leaving them out would lose good information.

## Consequences

- **What this buys:** 340 more usable fares, and a visible record of every disagreement.
- **What this costs:** for these bookings, the fare shown is calculated, not printed.
- **What it costs the client if I am wrong:** A's average fare would be 0.09% too high overall. A single booking could be off by more than 40%.
- **What would make me revisit this:** Rafiq confirming price adjustments of −25%, −10%, +15% or +30%, or a sharp rise in mismatches.

## What this survives

- **Rounding in B:** tested. B's totals differ from their parts by 1.06 taka at most, so the check must allow for rounding.
- **Not yet covered:** a booking with a wrong total and a missing part, which could not be worked out.
