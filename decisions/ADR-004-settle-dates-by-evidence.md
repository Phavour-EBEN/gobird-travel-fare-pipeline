# ADR-004: Settle two-reading dates with evidence and never guess the rest

- **Status:** Accepted
- **Date:** 2026-12-28
- **Decision owner:** Phavour-EBEN, data engineer

## Context

Both files mix day-month and month-day dates without saying which is which (finding F-03). 7,673 travel dates in A and 868 in B have two possible readings. The travel date decides which season a fare belongs to, and a wrong reading causes no error. The consolidators cannot be asked to change their format.

## Decision

We settle a date only when other evidence in the file proves it: the separator, the time between booking and travel, or the length of the trip. Bookings whose travel date stays unsettled are left out of the season figures only, and their number is shown beside those figures.

## Alternatives considered

### Alternative A: Read every date day first

- **How it would work:** one fixed rule, switching style only when day first is impossible.
- **Why it is attractive:** simple, and day first is the more common style in both files.
- **Why rejected:** at least 2,285 of A's travel dates would be wrong, and 1,034 of them would fall before the booking.

### Alternative B: Use the evidence, then guess day first for the rest

- **How it would work:** the same clues, but every booking ends up with a date.
- **Why it is attractive:** no booking is missing from the season figures.
- **Why rejected:** it presents guesses as facts and gains almost nothing. A's average for peak months is 70,124 without the undecided bookings and 69,893 with guesses.

## Consequences

- **What this buys:** every date used can be explained. On 14,832 known dates, the clues chose correctly 13,289 times, never wrongly, and gave no answer for 1,543.
- **What this costs:** 889 bookings (1.4%) are missing from the season figures, and the rule is longer to explain.
- **What it costs the client if I am wrong:** fares could be placed in the wrong season without anyone noticing.
- **What would make me revisit this:** a booking more than 120 days ahead, a trip outside 3 to 30 days, or a consolidator documenting its format.

## What this survives

- **Mixed styles in one column:** tested on both files.
- **Impossible dates:** tested. 39 travel dates in A are unreadable and are left out, not repaired.
- **Daily and hourly files:** tested by cutting B's bookings into 13 daily and 312 hourly files. Each file's own clear dates set the limits for its unclear booking dates, with a week's margin. None of the 791 unclear booking dates was settled differently from the full file, and 7 stayed undecided in the hourly files.
- **Trips outside the 120-day and 30-day limits:** the pipeline warns about them. There are none today.
- **Not yet covered:** settling A's booking dates relies on its IDs rising with time.
