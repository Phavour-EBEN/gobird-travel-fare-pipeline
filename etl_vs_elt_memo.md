# Memo: should we clean the files before or after storing them?

**To:** Rafiq Chowdhury, Head of Pricing
**From:** Phavour-EBEN, data engineer
**Date:** 31 December 2026

## The short answer

**Store every file first, exactly as it arrives, and clean a copy.** Your IT contractor suggested the opposite: clean each file first, and throw away the rows that fail. That sounds tidy, but it would throw away real bookings, and the database would not show that they ever existed.

The contractor is right about one thing: bad data must not reach your figures. We make sure of that in another way, described below.

## What would happen to your bookings

We tried the contractor's idea on your two files. A booking "fails" here when its destination, cabin, passenger number, fare, total or a readable date is missing.

| | Bookings now | Thrown away |
|---|---:|---:|
| Consolidator A | 61,146 | 347 (1%) |
| FlyAsia | 2,531 | **1,396 (55%)** |

Most of the FlyAsia bookings would go because the cabin is blank, although neither the average fare by airline nor the popular routes need the cabin.

- **Your most popular route would change.** Dhaka to Riyadh is first today, with 5,993 bookings against 5,973 for Dhaka to Doha. After the clean-up, Doha would be first, with 5,739 against 5,724, although no customer did anything different.
- **FlyAsia's average fares would move by up to 11%.** Singapore Airlines would look 11% more expensive, and Qatar Airways 10% cheaper.
- **Your overall average would hardly move,** by 0.3%, because FlyAsia is still small. So the mistake would be easy to miss, and it would grow as FlyAsia grows.

## Why the order matters

| | Clean first, then store | Store first, then clean |
|---|---|---|
| "Why is this number what it is?" | Look for the old file, if somebody kept it | We can show the file and the line |
| A cleaning rule was wrong | Find all the old files and load them again | Change the rule and run it again |
| Who can read the rules | Whoever wrote the program | Your senior analyst |
| What it costs | A smaller database | More storage. All original rows so far take 15 MB, about the size of a few photos |

Rules do turn out wrong. While we were testing hourly files, one of ours left 18 bookings without a booking date. The original rows were still there, so we changed the rule, ran it again, and the dates came back.

Some rules are also waiting for your answer, such as what a negative fare means. When you tell us, we can correct every past figure, not only the new ones.

## What building it taught us

We began by thinking that everything should be let in and sorted out later. Practising with broken files changed that. Some things do need to be stopped:

- **A file with the wrong columns or a broken row** is refused as a whole, and you get an email. We never drop single rows quietly.
- **A file that looks wrong inside,** such as fares 100 times too high, is stored, but your figures stop. You keep the last good ones until someone has looked.

So the contractor's worry was fair. The difference is that we stop and tell you, instead of throwing data away without a word.

## What I recommend

Keep the original rows, and do not delete any before cleaning. If storage ever becomes a problem, we can agree together on how many years to keep.
