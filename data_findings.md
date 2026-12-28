# Data findings — GoBird Travel

**Status:** draft in progress. Only F-01 is written up, so its severity may change once the other findings are ranked against it.

## Summary

Some bookings appear on more than one row of the same file: 220 extra rows from consolidator A and 130 from FlyAsia. Counting them would overstate route counts and shift average fares, by up to 2.57% for one airline in FlyAsia's figures. Each booking ID is therefore counted once, and every other row is set aside with a reason.

## Reconciliation

| Stage | Rows | Delta | Reason |
|---|---|---|---|
| A: received | 61,366 | | Rows in `fares_consolidator_a.csv`, excluding the header |
| A: one row per booking ID | 61,146 | −220 | F-01: 218 exact copies, 2 less complete versions |
| B: received | 2,661 | | Rows in `fares_consolidator_b.csv`, excluding the header |
| B: one row per booking ID | 2,531 | −130 | F-01: 103 exact copies, 23 less complete, 3 conflicting, 1 complementary |

## Findings, ranked by risk

### F-01: The same booking ID appears on more than one row — Severity: Medium

- **What it is:** 220 booking IDs in A and 130 in B appear exactly twice in their file. Most pairs are identical. In the rest, the two rows describe the same booking but differ in some details.

  | Reason a row was set aside | A | B | Needs someone to look? |
  |---|---|---|---|
  | Exact copy | 218 | 103 | No |
  | Less complete version | 2 | 23 | No |
  | Conflicting versions | 0 | 3 | Yes |
  | Complementary versions | 0 | 1 | Yes |

- **How I detected it:** I compared the number of rows with the number of distinct booking IDs, then compared the two rows of each repeated ID value by value. Removing only identical rows would have missed 29 of the 350. The queries are in `analysis/f01_repeated_rows.sql`.

- **Scale:** 0.36% of A's rows and 4.89% of B's.

- **Effect on the client's number:** averages use total fare in taka, and leave out dollar fares, negative fares and blank totals.

  | Figure | Every row | Each ID once |
  |---|---|---|
  | Average fare, A | 54,417.12 | 54,408.52 |
  | Average fare, B | 63,418.19 | 63,073.13 |
  | Average fare, both | 54,768.24 | 54,732.81 |
  | Biman average, B only (largest change) | 64,343 | 62,729 |
  | Dhaka to Riyadh bookings, both (busiest route) | 6,051 | 6,005 |

  Copies always push route counts up, but can move an average either way. The 22 busiest of the 38 routes keep their rank; 9 lower ones change.

- **What I did about it:** I set a rule that keeps one row per supplier and booking ID. It prefers the row with a known destination, then the one with more usable values, then the later line in the file. Every other row is set aside with a reason, and the raw tables keep everything. The rule has been tested in the analysis query and is not yet built into the pipeline.

  A known destination comes first because a missing amount can be worked out from the other amounts, but a missing destination cannot.

- **Residual risk:**
  - Rafiq defined a booking as one row in a file. Counting each ID once departs from that wording, and he has not yet confirmed it.
  - Three FlyAsia bookings disagree on the number of passengers: FA-91015, FA-91050 and FA-92309. The later line was kept, which does not prove it is right. None of the three requested figures uses passenger numbers.
  - For FA-90801, one row has the destination and the other has the base fare. The row with the destination was kept, so its base fare reads zero.
  - "Later line" does not necessarily mean "newer". This needs revisiting once dated or hourly files arrive.
  - B's share of repeats is about 14 times A's. The cause is unknown, so the rate should be monitored.

## Looked wrong, is not wrong

| Apparent problem | Why it looks wrong | Why it is actually fine |
|---|---|---|

_To be completed as the other findings are written up._

## Could not verify

- Whether Rafiq agrees that a repeated booking ID counts as one booking.
- Why the consolidators send repeated rows, and which version they consider final.
