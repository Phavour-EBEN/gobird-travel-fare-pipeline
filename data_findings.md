# Data findings — GoBird Travel

**Status:** draft in progress. F-01 to F-09 are written up. Severities may change once the other findings are ranked against them.

## Summary

The two files overlap: 160 bookings appear in both under different IDs, with different totals. Simply adding the files together would overstate bookings by 4.13% in the 13 days they share. Each pair is counted once in combined figures, and each supplier's own total stays visible.

Both files mix day-month and month-day dates. Other evidence in the files settles all but 889 travel dates (1.4%). Those bookings are left out of the season figures rather than guessed, and still count everywhere else.

The files write the same airlines and cities in many ways, such as `Dhaka`, `Dacca` and `DAC`. Unless every name is matched, the wrong route comes first: Dhaka to Doha instead of Dhaka to Riyadh. Riyadh leads by only 20 bookings, so the two should be reported as almost level.

In A, 150 fares are in dollars and 95 are negative. Ignoring both would lower A's average fare by 0.57%. They are left out of the averages until GoBird confirms an exchange rate and what a negative fare means, and still count as bookings.

Also in A, 340 printed totals do not match their parts. The parts are used instead, which raises A's average fare by 0.09%. Another 55 bookings share an impossible return date, 1 June 2025, which looks like a system default. None of the requested figures uses it.

B leaves many values blank, including 163 totals and 57 destinations. Nearly all the totals can be worked out from their parts. Reading them as zero instead would lower B's average fare by 6.53%. Destinations that cannot be proved are shown as "Unknown".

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

For the season figures only, each supplier's bookings also need a settled travel date:

| Stage | Rows | Delta | Reason |
|---|---|---|---|
| A: with a settled travel date | 60,343 | −803 | F-03: 764 with two readings, 39 unreadable |
| B: with a settled travel date | 2,445 | −86 | F-03: 86 with two readings |

For average fares only, A's bookings also need a positive fare in taka:

| Stage | Rows | Delta | Reason |
|---|---|---|---|
| A: with a positive taka fare | 60,901 | −245 | F-04: 150 in dollars. F-05: 95 negative |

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

### F-03: Dates that can be read two ways — Severity: High

- **What it is:** both files mix day-month and month-day dates in the same columns, with nothing to say which is which. `05/06/2026` could be 5 June or 6 May. Both are real dates, so a wrong reading causes no error. A few travel dates in A cannot be read at all, such as `31/02/2026`.

- **How I detected it:** some dates have only one possible reading, such as `15-10-2026` (day first) and `11-28-2026` (month first). Counting these showed that both styles occur in A's dates with `/` and in B's dates with `-`. A's dates with `.` and B's with `/` were day first in every clear case. The queries are in `analysis/f03_two_reading_dates.sql`.

- **Scale:** 7,673 travel dates in A and 868 in B have two readings. I settled most of them from other evidence in the file, applying each clue only where the ones before it had not given an answer.

  | How the travel date was settled | A | B |
  |---|---|---|
  | Only one reading is possible | 53,434 | 1,663 |
  | Its separator is only ever used day first | 231 | 155 |
  | Travel is 1 to 120 days after booking | 5,596 | 503 |
  | The trip lasts 3 to 30 days | 1,082 | 124 |
  | **Not settled: still two readings** | **764** | **86** |
  | **Not settled: unreadable** | **39** | **0** |
  | Total | 61,146 | 2,531 |

  Every booking date could be settled. A's booking IDs rise with booking date, so a date must fit between its neighbours. In B, only one reading falls within the 13 days the file covers.

- **Effect on the client's number:** this affects how fares move with the seasons. Reading every date one way gives these errors among the settled travel dates:

  | Every date read as | A: wrong month or day | A: travel before booking | B: wrong month or day | B: travel before booking |
  |---|---|---|---|---|
  | Day first | 2,285 | 1,034 | 64 | 45 |
  | Month first | 4,624 | 2,023 | 718 | 562 |

  Quiet months are distorted most, because misplaced bookings make up a larger share of them. For A:

  | Travel month | By evidence | All day first | All month first |
  |---|---|---|---|
  | December 2025, average fare | 74,441 | 74,823 | 75,482 |
  | December 2025, bookings | 4,171 | 4,087 | 3,989 |
  | December 2026, average fare | 48,709 | 48,484 | 50,422 |
  | December 2026, bookings | 547 | 682 | 836 |

  Reading one way also puts 329 (day first) or 616 (month first) of A's bookings before July 2025, when the file starts. Average fare by airline and the route counts do not use the travel date, so they are not affected.

- **What I did about it:** I set a rule that uses the clues above and never guesses. The 889 bookings without a settled travel date are left out of the season figures only, and their number is shown beside those figures. They still count towards airline averages and routes. The rule has been tested in the analysis query and is not yet built into the pipeline.

  To test the last two clues, I took 14,832 dates with only one reading, added the swapped version, and let the clues choose. They chose correctly 13,289 times, never chose wrongly, and gave no answer for 1,543.

- **Residual risk:**
  - The limits of 120 days and 30 days come from these files, not from either consolidator. Every clear travel date is within 120 days of booking. Trip length also held, except for 55 bookings in A whose return date looks like a system default (F-09). New data could break either limit, so exceptions need to be flagged.
  - Settling A's booking dates relies on its IDs rising with time. That held for every clear date, but it is not a promise from the consolidator.
  - 846 of the 850 undecided bookings are one-way, so the season figures slightly under-represent one-way trips.

### F-08: The same airline or city is written in many ways — Severity: High

- **What it is:** both files name the same 12 airlines and 38 routes, but under 51 airline names and 534 route labels. There are three kinds of difference:

  | Kind | Examples |
  |---|---|
  | Typing | `Dhaka`, `DHAKA` and ` Dhaka`; `Cox's Bazar` and `Coxs Bazar` |
  | Two names for one city | `Dacca` and `Dhaka`; `Chittagong` and `Chattogram`; `Riyad` and `Riyadh`; `KL` and `Kuala Lumpur` |
  | Names in A, airport codes in B | `Dhaka` and `DAC` |

- **How I detected it:** I listed every distinct airline and city in both files, then grouped the ones that mean the same thing. The queries are in `analysis/f08_airline_and_city_names.sql`.

- **Scale:** in A, 12 airline codes are written in 48 ways, and 17 cities appear under 26 names even after the typing is tidied.

- **Effect on the client's number:** it changes the most popular route. Bookings from Dhaka, both suppliers, each booking counted once:

  | Dhaka to | Typing tidied only | Every name matched |
  |---|---|---|
  | Riyadh | 3,106 (4th) | 5,993 (1st) |
  | Doha | 4,673 (1st) | 5,973 (2nd) |
  | Dubai | 4,537 (2nd) | 5,844 (3rd) |
  | Abu Dhabi | 4,513 (3rd) | 5,790 (4th) |
  | Jeddah | 2,996 (5th) | 5,735 (5th) |

  With the names left exactly as printed, the largest label is `Dhaka > Doha` with only 961 bookings, and the average fare table would list each airline several times.

- **What I did about it:** I set a rule. Airlines are grouped by their cleaned code, and cities are matched to airport codes through a fixed lookup table. A name that is not in the table is flagged, never guessed. The table matches every city in A and every real airport code in B. The rule has been tested in the analysis query and is not yet built into the pipeline. See `decisions/ADR-008-match-names-with-a-lookup-table.md`.

- **Residual risk:**
  - Riyadh leads Doha by only 20 bookings, and 51 bookings from Dhaka have no known destination (F-07). The first two routes should be reported as almost level.
  - A new spelling will not match until someone adds it to the table.
  - Each direction is counted as its own route, so Dhaka to Sylhet and Sylhet to Dhaka are separate. Rafiq has not confirmed this.

### F-05: Negative fares — Severity: Medium

- **What it is:** 95 bookings in A have a negative base fare and total. Their taxes and fees are positive. B has none.

- **How I detected it:** I checked the sign of every amount, then compared these bookings with normal ones. The queries are in `analysis/f04_f05_dollar_and_negative_fares.sql`.

  | Evidence | Result |
  |---|---|
  | Total equals minus the full price (base + taxes + fees) | 95 of 95 |
  | Typical size, ignoring the sign, against the usual price for the route and cabin | 95% |
  | A positive booking exists with the same airline, route and base fare | 0 of 95 |

  If these were refunds of separate bookings, some of the originals should be in the file. None were found, so they may be cancellations recorded on the booking itself, or sign mistakes. The file does not say which.

- **Scale:** 0.16% of A's bookings, across all 12 airlines.

- **Effect on the client's number:** keeping them lowers A's average fare from 54,409 to 54,228 (−0.33%). Qatar Airways moves most, by −0.61%.

- **What I did about it:** I set a working rule. Negative fares are left out of the averages, flagged, and still counted as bookings on their route. The rule has been tested in the analysis query and is not yet built into the pipeline.

- **Residual risk:** if they are cancellations, Rafiq may want them removed from the route counts too. If they are sign mistakes, they belong in the averages as positive fares, which would raise A's average by only 0.02%.

### F-04: Fares in dollars among taka fares — Severity: Medium

- **What it is:** 150 bookings in A are priced in dollars, written `USD` (63), `US$` (49) or `usd` (38). All of B is in taka.

- **How I detected it:** I listed every value in the currency column, then compared the amounts. Dollar totals run from 29.58 to 3,011.69, while the smallest positive taka total is 2,336.38.

  To check that the label is right, I divided the usual taka price for the same route and cabin by each dollar total. The middle value is about 122 taka per dollar, which is a believable exchange rate. It is only a rough estimate, because fares vary widely: half the values fall between 94 and 154.

- **Scale:** 0.25% of A's bookings, across all 12 airlines.

- **Effect on the client's number:** reading dollars as taka lowers A's average fare from 54,409 to 54,276 (−0.24%). Emirates moves most, by −0.39%. Together with the negative fares in F-05, the average falls to 54,097 (−0.57%).

- **What I did about it:** I set a working rule. Dollar fares are left out of the averages until GoBird supplies an official exchange rate, and still counted as bookings on their route. I did not convert them at the estimated rate, because that would present an estimate as a fact. The rule has been tested in the analysis query and is not yet built into the pipeline.

- **Residual risk:** 150 real fares are missing from the averages for now. The effect is small: converting them at any rate from 110 to 130 would raise A's average by 0.05% or less.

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

### F-07: Missing and unusable values — Severity: Medium

- **What it is:** B leaves many values blank or fills them with placeholders such as `TBA`, `BDT --`, `XXX`, `N/A` or a zero fare. Some can be worked out from other values in the files.

  | Gap in B (2,531 bookings) | Missing | Can be filled | How |
  |---|---|---|---|
  | Total | 163 | 162 | Base + taxes + fees |
  | Base fare | 41 | 40 | Total − taxes − fees |
  | Destination | 57 | 1 | Matching booking in A (F-02) |
  | Cabin class | 1,266 | 78 | Matching booking in A (F-02) |
  | Passengers | 14 | 0 | |

  A has fewer gaps: 259 blank cabin classes, 49 blank or zero passenger counts, and 39 unreadable travel dates (covered in F-03). Its airlines and routes are complete.

- **How I detected it:** I listed the values and formats in every column, then counted the ones that could not be used. The queries are in `analysis/f07_missing_values.sql`.

- **Scale:** 6.4% of B's totals, 2.3% of its destinations and 50% of its cabin classes.

- **Effect on the client's number:** it depends on how blanks are handled. For B's average fare:

  | Blank totals | Average fare, B | Error | Largest error for one airline |
  |---|---|---|---|
  | Worked out from the parts | 63,135 | | |
  | Skipped | 63,073 | −0.10% | −1.43% (Qatar Airways) |
  | Read as zero | 59,011 | −6.53% | −8.91% (Qatar Airways) |

  The bookings with an unknown destination cannot be counted on any route. Cabin class and passengers do not affect the three requested figures.

- **What I did about it:** I set a rule that fills a value only when the files prove it, and flags every filled value. The other 56 unknown destinations are shown as "Unknown" beside the routes and still count in airline averages. FA-92159 has neither a base fare nor a total, so it is left out of averages and still counts on its route. The rule has been tested in the analysis query and is not yet built into the pipeline. See `decisions/ADR-007-fill-only-what-the-files-prove.md`.

  The filled base fares are believable: taxes are 10.1% to 21.8% of them, against 10% to 22% where the base fare is printed.

- **Residual risk:**
  - Route counts for B are up to 56 bookings too low, and the files do not say on which routes.
  - Cabin class cannot be judged from price, because the ranges overlap. Any future figure by cabin would cover only about half of B.

### F-06: Totals that do not match their parts — Severity: Low

- **What it is:** in 340 of A's bookings, base fare + taxes + fees does not equal the printed total. In all 340, the total is exactly the base fare multiplied by one of four numbers, so the taxes and fees appear never to have been added.

  | Total equals base × | Bookings | Total against the sum of the parts |
  |---|---|---|
  | 0.75 | 90 | 38.9% too low |
  | 0.90 | 78 | 26.2% too low |
  | 1.15 | 92 | 5.4% too low |
  | 1.30 | 80 | 7.0% too high |

- **How I detected it:** I added up the parts of every booking and compared the result with the total. I then tested whether the total or the parts were at fault. The queries are in `analysis/f06_totals_that_do_not_add_up.sql`.

  | Evidence that the total is at fault | Result |
  |---|---|
  | Bookings that do add up, with a base above 10,000, whose total fits one of the four multiples | 0 of 42,080 |
  | Taxes as a share of the base fare | 10% to 22%, the same as in all other bookings |
  | Total is lower than the base fare alone | 168 of 340 |

- **Scale:** 0.56% of A's bookings, across all 12 airlines.

- **Effect on the client's number:** using the printed totals gives A an average fare of 54,409. Using the parts gives 54,457, so the printed totals are 0.09% too low. SriLankan Airlines moves most, by −0.19%. The errors partly cancel in an average, but a single booking can be more than 40% too low.

- **What I did about it:** I set a working rule. For these bookings, the fare is base + taxes + fees. The printed total is kept and the booking is flagged. Unlike the dollar and negative fares, nothing has to be assumed from outside the file. The rule has been tested in the analysis query and is not yet built into the pipeline. The averages quoted in the other findings use printed totals.

- **Residual risk:**
  - The multiples look like price adjustments of −25%, −10%, +15% and +30%. If GoBird really charges these, the printed total may be what the customer paid, and the rule should change.
  - Two of these bookings are also in B (GB459740 and GB459813), but B's taxes and fees differ from A's, so they cannot confirm which figure is right.

### F-09: Return dates that look like a system default — Severity: Low

- **What it is:** 55 bookings in A have a return date before their departure. All 55 returns are the same day, 1 June 2025, written in four ways. They do not look like reversed trips: the consolidator's system probably fills in this date when none is given.

- **How I detected it:** I looked for trips where no reading of the dates gives a stay of 3 to 30 days, then listed them. The queries are in `analysis/f09_default_return_date.sql`.

  | Evidence | Result |
  |---|---|
  | Bookings in A that return on 1 June 2025 | 55, and none has a possible stay |
  | Bookings with any other return date and an impossible stay | 0 in A, 0 in B |
  | Earliest clear departure in A | 3 July 2025 |
  | Next earliest clear return in A | 9 July 2025 |
  | Spread | All 12 airlines and all 4 sales channels |
  | Base fare against the usual one for the route and cabin | 97% |

- **Scale:** 0.15% of A's bookings that have a return date. B has none.

- **Effect on the client's number:** none, if the bookings are kept. The three requested figures do not use the return date. Deleting the bookings would remove 55 sales and move A's average fare from 54,409 to 54,416 (0.01%).

  A later figure on trip length would be wrong: these trips would last −290 days on average, pulling A's average stay from 16.5 days to 15.9.

- **What I did about it:** I set a rule. The date is treated as unknown and flagged, and the booking, fare and route are kept. It is not treated as one-way, which is what a blank return date means. The rule has been tested in the analysis query and is not yet built into the pipeline. See `decisions/ADR-009-treat-default-return-date-as-unknown.md`.

- **Residual risk:**
  - The consolidator has not confirmed that this is a default date.
  - Travel dates are settled for 52 of the 55. The other 3 have two readings and are already among the unsettled dates in F-03.
  - A different default date could appear later. The pipeline needs to flag any return before departure.

## Looked wrong, is not wrong

| Apparent problem | Why it looks wrong | Why it is actually fine |
|---|---|---|
| B's totals do not exactly equal their parts in 1,312 of the 2,328 bookings that can be checked | The amounts do not add up | The largest difference is 1.06 taka. B writes some amounts in whole taka, so this is rounding |

_To be completed as the other findings are written up._

## Could not verify

- Whether Rafiq agrees that a repeated booking ID counts as one booking.
- Why the consolidators send repeated rows, and which version they consider final.
- Whether the 160 matching bookings are one sale reported by both consolidators.
- Which consolidator's total GoBird actually paid for those bookings.
- The travel dates of the 850 bookings that still have two readings.
- Which exchange rate GoBird uses, and whether it applies on the booking date or the payment date.
- Whether a negative fare is a refund, a cancellation or a mistake.
- Whether GoBird uses price adjustments of −25%, −10%, +15% or +30%.
- The destinations of 56 bookings in B, and the price of FA-92159.
- Whether 1 June 2025 is a default return date in consolidator A's system.
- Whether Rafiq wants the two directions of a route counted separately or together.
