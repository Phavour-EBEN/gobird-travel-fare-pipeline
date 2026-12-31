# Change request: hourly files, a file ten times bigger, and a late day

**Status: rehearsed on 31 December 2026 with our own files.** The instructor's files have not arrived yet. Their results will be added here.

## Result

| Asked for | Result |
|---|---|
| Hourly files from both consolidators for 48 hours | All 96 files loaded, with no change to the schedule or the loader |
| One file at about 10x normal volume | 613,660 rows went through the whole pipeline in 6 minutes |
| A day that arrives late, loaded with Airflow's backfill | Its 48 files appear in the figures once |
| Running the backfill again | No figure changed |

The rehearsal found two problems in the pipeline. Both are fixed (see "What we had to change").

## How it was rehearsed

`scripts/make_rehearsal_files.py` cuts the two original files into pieces: a history up to 2 September 2026, one file per hour for 3, 4 and 5 September, and a copy of consolidator A's file ten times over with new booking IDs. The pieces hold every original row exactly once, so the final figures must equal those from the original files.

Everything ran in Airflow, in a separate database, in this order:

1. The history and the 96 hourly files of 4 and 5 September. 3 September was held back.
2. The files of 3 September were released, and a backfill was started together with a normal run.
3. The same backfill was run again, also together with a normal run.
4. The file ten times bigger.

The backfill covered three hourly runs (00:00 to 02:00 on 3 September), not all 24. Each run loads every waiting file, so the first one loaded the whole day and the others found nothing new.

## Rows per file and per day

| Files | Files from A | Rows from A | Files from B | Rows from B |
|---|---:|---:|---:|---:|
| History, up to 2 September | 1 | 61,025 | 1 | 1,985 |
| 3 September (late) | 24 | 123 | 24 | 202 |
| 4 September | 24 | 87 | 24 | 245 |
| 5 September | 24 | 131 | 24 | 229 |
| **Total** | **73** | **61,366** | **73** | **2,661** |
| Ten times bigger | 1 | 613,660 | | |

The totals equal the original files. The rows in each hourly file are listed at the end.

Bookings per day in the figures. They are lower than the rows because a repeated booking counts once, and a booking that both consolidators sent counts once in the combined figure:

| Booking date | Before the backfill: A, B, combined | After it: A, B, combined | After the second one |
|---|---|---|---|
| 2 September | 123, 195, 305 | 123, 195, 305 | no change |
| **3 September** | **none** | **122, 196, 301** | **no change** |
| 4 September | 87, 233, 308 | 87, 233, 308 | no change |
| 5 September | 130, 219, 333 | 130, 219, 333 | no change |

## The figures before and after

| Figure | Before the backfill | After the first | After the second |
|---|---:|---:|---:|
| Bookings, both suppliers | 63,216 | 63,517 | 63,517 |
| Bookings with a usable fare | 62,972 | 63,271 | 63,271 |
| Average fare, in taka | 54,810.93 | 54,817.58 | 54,817.58 |

Average fare by airline, in taka:

| Airline | Before the backfill | After the first | After the second |
|---|---:|---:|---:|
| Air India | 54,433.58 | 54,466.59 | 54,466.59 |
| Biman Bangladesh Airlines | 53,940.33 | 53,946.67 | 53,946.67 |
| Emirates | 55,017.64 | 55,010.82 | 55,010.82 |
| Etihad Airways | 55,464.25 | 55,426.59 | 55,426.59 |
| Malaysia Airlines | 54,185.71 | 54,261.80 | 54,261.80 |
| Novoair | 55,321.84 | 55,320.77 | 55,320.77 |
| Qatar Airways | 53,479.86 | 53,515.26 | 53,515.26 |
| Saudia | 54,540.85 | 54,450.56 | 54,450.56 |
| Singapore Airlines | 55,757.32 | 55,824.51 | 55,824.51 |
| SriLankan Airlines | 55,562.17 | 55,563.74 | 55,563.74 |
| Thai Airways | 55,278.48 | 55,237.54 | 55,237.54 |
| US-Bangla Airlines | 54,717.77 | 54,753.49 | 54,753.49 |

The full tables for popular routes (39 rows), fares by season (23 rows) and airline fares by day (5,182 rows) were also compared, using a checksum of every row. After the first backfill, after the second, and in the real database built from the original files, they were identical.

## Run times

| Run | Loading | Whole run |
|---|---:|---:|
| Nothing new to load | 1 to 3 s | 2 min 26 s to 3 min 49 s |
| History and 96 hourly files | 14 s | 3 min 23 s |
| 613,660 rows in one file | 41 s | **5 min 59 s** |

The time between two runs of the same kind varies with what else the computer is doing. The slowest part is the cleaning and matching: 1 min 30 s on a normal run, 4 min 29 s with the big file.

A backfill of a whole day is 24 hourly runs. At about 2 min 40 s each, that is roughly an hour. This is worked out, not measured. The late day is already in the figures after the first run, so a backfill of a single hour is enough.

## What we had to change

1. **Dates in B's small files.** A booking date such as `03/09/2026` can be read two ways. It was settled with the clear dates in the same file, but some hourly files have none, and 18 bookings lost their booking date. No date was wrong. It is now settled with the 20 nearest booking IDs on each side, whichever file they came in (ADR-004).
2. **A backfill and a normal run worked at the same time.** Airflow limits the two separately. Each run now waits for its turn (ADR-021). In the rehearsal four runs waited, one of them for 21 minutes, and no two worked together.

The schedule did not change: the pipeline already ran every hour and picks up any new file (ADR-014).

## What to know when the real files arrive

- **Expect a few "small file" emails.** The first two hourly files from each supplier were reported as small, because they were compared with the large history file (ADR-020). They were loaded, and nothing needs to be done.
- **The limit for a quiet supplier is still 26 hours,** which suits nightly files. On the day the hourly files start, change `quiet_after_hours` in `dbt/dbt_project.yml` to 3 for the email, and `error_after` in `dbt/models/staging/_sources.yml` to 6 for a failed run. Change it back to 26 and 50 afterwards (ADR-019).
- **Not tested:** ten times the volume in every file for months. Each run cleans all bookings again, so run times will grow with the history.

## Rows in each hourly file

| Hour | A, 3 Sep | B, 3 Sep | A, 4 Sep | B, 4 Sep | A, 5 Sep | B, 5 Sep |
|---|---:|---:|---:|---:|---:|---:|
| 00 | 5 | 8 | 3 | 10 | 5 | 9 |
| 01 | 5 | 8 | 4 | 10 | 5 | 10 |
| 02 | 5 | 9 | 3 | 10 | 6 | 9 |
| 03 | 5 | 8 | 4 | 10 | 5 | 10 |
| 04 | 5 | 9 | 4 | 11 | 6 | 9 |
| 05 | 5 | 8 | 3 | 10 | 5 | 10 |
| 06 | 5 | 8 | 4 | 10 | 6 | 9 |
| 07 | 6 | 9 | 4 | 10 | 5 | 10 |
| 08 | 5 | 8 | 3 | 10 | 6 | 9 |
| 09 | 5 | 9 | 4 | 11 | 5 | 10 |
| 10 | 5 | 8 | 3 | 10 | 6 | 9 |
| 11 | 5 | 9 | 4 | 10 | 5 | 10 |
| 12 | 5 | 8 | 4 | 10 | 5 | 10 |
| 13 | 5 | 8 | 3 | 10 | 6 | 9 |
| 14 | 5 | 9 | 4 | 11 | 5 | 10 |
| 15 | 6 | 8 | 4 | 10 | 6 | 9 |
| 16 | 5 | 9 | 3 | 10 | 5 | 10 |
| 17 | 5 | 8 | 4 | 10 | 6 | 9 |
| 18 | 5 | 8 | 3 | 10 | 5 | 10 |
| 19 | 5 | 9 | 4 | 11 | 6 | 9 |
| 20 | 5 | 8 | 4 | 10 | 5 | 10 |
| 21 | 5 | 9 | 3 | 10 | 6 | 9 |
| 22 | 5 | 8 | 4 | 10 | 5 | 10 |
| 23 | 6 | 9 | 4 | 11 | 6 | 10 |
| Total | 123 | 202 | 87 | 245 | 131 | 229 |
