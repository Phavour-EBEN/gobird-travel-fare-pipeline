# ADR-007: Fill a missing value only when the files prove it, and show the rest as unknown

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer

## Context

B leaves many values blank or unusable (finding F-07): 163 totals, 41 base fares, 57 destinations and 1,266 cabin classes out of 2,531 bookings. Some can be worked out from other values. Others cannot. A blank means "unknown", which is not the same as zero.

## Decision

We fill a value only when the files prove it, and flag every value we fill:

- a missing total is base + taxes + fees;
- a missing or zero base fare is total − taxes − fees;
- a missing destination or cabin class comes from the matching booking in A, if there is one.

Everything else stays unknown and is counted. Bookings with an unknown destination are shown as "Unknown" beside the routes and still count in airline averages. A booking whose price cannot be worked out is left out of averages and still counts on its route.

## Alternatives considered

### Alternative A: Leave out any booking with a gap

- **How it would work:** only complete rows reach the figures.
- **Why it is attractive:** simple, and every value shown was printed by a consolidator.
- **Why rejected:** half of B has no cabin class, which none of Rafiq's three figures uses. We would lose half the bookings for no benefit.

### Alternative B: Estimate every gap

- **How it would work:** take the usual price for a missing fare, the most common route for a missing destination, and guess the cabin from the price.
- **Why it is attractive:** no gaps in any table.
- **Why rejected:** estimates would look like facts. Price ranges overlap between cabins, and nothing in these rows points to the destination.

### Alternative C: Skip blank totals when averaging

- **How it would work:** average only the totals that were printed.
- **Why it is attractive:** it is what a database does by default.
- **Why rejected:** it ignores 162 fares the file already gives us in parts, and moves one airline's average in B by 1.43%.

## Consequences

- **What this buys:** 162 more usable totals and 40 more usable base fares, each traceable to the values it came from.
- **What this costs:** a flag on every filled value, and an "Unknown" line in the routes table.
- **What it costs the client if I am wrong:** little. Filled values are flagged, so they can be removed by changing one rule.
- **What would make me revisit this:** a rise in unknown destinations, or a new figure that needs cabin class or passenger numbers.

## What this survives

- **Different ways of writing "missing":** tested with blank, `TBA`, `BDT --`, `0`, `XXX` and `N/A`.
- **Both price fields missing:** tested. FA-92159 stays without a price instead of becoming zero.
- **A new way of writing "missing":** the pipeline warns about any passenger count, base fare, total, cabin or city it does not recognise, and any missing tax or fee.
- **The rules in the pipeline:** tested. Every booking gets the same fare, base fare, destination and cabin class as in the diagnosis, apart from the 1 destination and 78 cabin classes now filled from A.
