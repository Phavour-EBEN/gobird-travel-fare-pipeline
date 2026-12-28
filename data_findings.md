# Data findings — GoBird Travel

**Status:** draft in progress. F-01 and F-02 are written up. Severities may change once the other findings are ranked against them.

## Summary

The two files overlap: 160 bookings appear in both under different IDs, with different totals. Simply adding the files together would overstate bookings by 4.13% in the 13 days they share. Each pair is counted once in combined figures, and each supplier's own total stays visible.

Some bookings also appear on more than one row of the same file: 220 extra rows from consolidator A and 130 from FlyAsia. Counting them would overstate route counts and shift average fares, by up to 2.57% for one airline in FlyAsia's figures. Each booking ID is therefore counted once, and every other row is set aside with a reason.

## Reconciliation

| Stage | Rows | Delta | Reason |
|---|---|---|---|
| A: received | 61,366 | | Rows in `fares_consolidator_a.csv`, excluding the header |
| A: one row per booking ID | 61,146 | −220 | F-01: 218 exact copies, 2 less complete versions |
| B: received | 2,661 | | Rows in `fares_consolidator_b.csv`, excluding the header |
| B: one row per booking ID | 2,531 | −130 | F-01: 103 exact copies, 23 less complete, 3 conflicting, 1 complementary |
| A and B together | 63,677 | | 61,146 + 2,531 |
| Combined, each pair counted once | 63,517 | −160 | F-02: bookings present in both files. B's row is kept and linked, but not counted again |

## Findings, ranked by risk

### F-02: The same bookings appear in both files under different IDs — Severity: High

- **What it is:** 160 bookings in FlyAsia's file match a booking in A. The booking IDs differ, but the trip is the same. The two suppliers never agree on the total fare.

- **How I detected it:** booking IDs cannot link the two files, so I matched on the details of the trip, after giving both files the same airport codes and date and number formats. The queries are in `analysis/f02_bookings_in_both_files.sql`.

  | Evidence | Result |
  |---|---|
  | Airline, route, booking date, travel dates, passengers and base fare all agree | 159 of 160 |
  | The remaining pair (FA-92389) | B's destination is missing; everything else agrees |
  | Each booking belongs to only one pair | Yes |
  | Bookings where everything agrees except the base fare | 0 |
  | Pairs whose cabin class contradicts | 0 (B's cabin is blank in 78) |
  | Position in B | One unbroken block, FA-92372 to FA-92531, the last 160 IDs in the file |

  Base fares were allowed to differ by up to 2 taka, because B rounds some amounts. Matching to the last decimal found only 121 pairs.

- **Scale:** 6.3% of B's bookings. All of them fall in the 13 days covered by both files, 24 August to 5 September 2026.

- **Effect on the client's number:** counting each pair twice adds 160 bookings that did not happen.

  | Figure, both suppliers | Pair counted twice | Pair counted once | Error |
  |---|---|---|---|
  | Bookings, whole files | 63,677 | 63,517 | 0.25% |
  | Bookings, shared 13 days | 4,036 | 3,876 | 4.13% |
  | Average fare, whole files | 54,732.81 | 54,743.10 | −0.02% |
  | Average fare, shared 13 days | 57,748.76 | 58,045.27 | −0.51% |
  | Biman average, shared 13 days (largest change) | 56,102 | 56,806 | −1.24% |

  In the shared 13 days, counting twice puts Dhaka to Dubai (556) ahead of Dhaka to Riyadh (554). Counted once, they tie at 542.

  The whole-file error looks small only because A covers 14 months and B covers 13 days. If the overlap continues, the error in new figures will be closer to the 13-day one.

  The suppliers also disagree on price. The base fares match, but taxes and fees do not. Across the 150 pairs where both give a total, none agree: B's is typically 1.8% lower, ranging from 13.1% lower to 9.9% higher.

- **What I did about it:** I set a working rule. Both rows are kept and linked as a pair. Routes and combined averages count the pair once, using A's total because A's rows are more complete. Each supplier's own average keeps its own total, so the disagreement stays visible. The rule has been tested in the analysis query and is not yet built into the pipeline.

- **Residual risk:**
  - The evidence that these are the same sales is strong, but neither supplier has confirmed it.
  - Using A's total is an assumption. If GoBird actually paid FlyAsia's price, the combined averages need B's total instead.
  - Rafiq's definition, one row in a file, would count these bookings twice.
  - Matching on trip details could wrongly join two customers with identical trips and fares. No sign of this was found, but the chance rises with volume.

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
- Whether the 160 matching bookings are one sale reported by both consolidators.
- Which consolidator's total GoBird actually paid for those bookings.
