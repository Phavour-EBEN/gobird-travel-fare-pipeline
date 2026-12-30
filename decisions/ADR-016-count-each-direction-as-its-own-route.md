# ADR-016: Count each direction as its own route, and name the pair of cities beside it

- **Status:** Accepted
- **Date:** 2026-12-30
- **Decision owner:** Phavour-EBEN, data engineer. Rafiq still has to confirm it.

## Context

Rafiq asked for the most popular routes but did not say whether Dhaka to Chattogram and Chattogram to Dhaka are one route or two. All bookings start in Bangladesh, so the question affects only the 6 pairs of cities inside the country. They hold 25,922 of the 63,461 bookings with a known route.

## Decision

Each direction is a separate route. A `city_pair` column holds the two cities in the same order for both directions, so they can be added together.

A return trip is one booking, and counts once under its outward direction.

## Alternatives considered

### Alternative A: Count both directions as one route

- **How it would work:** the table has 32 rows instead of 38, one for each pair of cities.
- **Why it is attractive:** it is shorter, and shows all the demand between two cities at once.
- **Why rejected:** Rafiq uses the figures to set prices. If one direction became busier than the other, such as before Eid, this table would hide it.

### Alternative B: Make two tables, one for each view

- **How it would work:** one table by direction and one by pair of cities.
- **Why it is attractive:** each question has a table that answers it.
- **Why rejected:** two "popular routes" tables with different numbers would repeat the problem Rafiq already has, where two analysts produced different answers.

## Consequences

- **What this buys:** demand can be seen in each direction, and still be added up for both.
- **What this costs:** routes inside Bangladesh look smaller, because their bookings are split over two rows.
- **What it costs the client if I am wrong:** the five most popular routes are the same either way. From sixth place down, the order would change: Chattogram and Sylhet have 4,473 bookings together, or 2,256 and 2,217 apart.
- **What would make me revisit this:** Rafiq preferring one row for each pair of cities.

## What this survives

- **A missing destination:** tested. The 56 bookings appear under "Unknown", without a rank (ADR-007).
- **A tie:** tested. Routes with the same number of bookings share a rank.
- **Not yet covered:** a trip with more than two cities. Neither file has a column for one.
