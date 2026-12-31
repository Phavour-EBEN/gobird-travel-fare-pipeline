# Post-mortem: fares in paisa reached the figures

**Type:** practice drill, run in a separate copy of the database. Rafiq's real figures were never affected.
**Date:** 31 December 2026. All times are UTC.

## Summary

A nightly file from consolidator A had its fares in paisa instead of taka, so they were 100 times too big. The pipeline accepted it and published an average fare 23% too high. No alert was sent. We found it only because we were looking for it. A new check now stops such a file, and the same mistake was caught when we repeated it.

## Impact on Rafiq's numbers

| | Before | With the wrong file |
|---|---:|---:|
| Average fare, both suppliers | 54,812 taka | 67,652 taka |
| Average fare on 8 September | no bookings yet | 5,509,318 taka |
| Average for Biman Bangladesh Airlines | 53,911 taka | 65,589 taka |

150 bookings out of about 64,000 were enough to do this. In real life, Rafiq would have compared airlines and set prices from these figures. The popular routes were right, because they only count bookings.

## Timeline

| Time | What happened |
|---|---|
| 10:41 | The file arrives, and a run starts |
| 10:42 | The run finishes green. The wrong average is published, and no email is sent |
| 10:49 | A corrected file has been loaded, and the figures are right again |
| 11:10 | With the new check in place, a second file in paisa is stopped. An email names the file, and the figures do not change |
| 11:11 | Its corrected file is loaded, and the new figures are published |
| 11:14 | A file with only three fares, in dollars, is stopped too |
| 11:20 | That file has been withdrawn by hand, and the figures are up to date |

## Root cause

The pipeline checked that the bookings were complete, but not that the fares made sense. Every test asked whether a booking was lost, repeated or badly written. A fare of 5,509,318 taka is a properly written number, so it passed.

The check that figures match the bookings did not help either: the wrong average matched the wrong fares perfectly.

## Why the pipeline did not catch it

- The loader looks at the shape of a file, not at the meaning of its values.
- We had measured how much fares vary when we studied the data, but we had not turned that into a check.

## What went well

- The corrected file replaced all 150 wrong bookings without anyone editing the database, and nothing was counted twice.
- The original rows were still in the raw tables, so it was easy to see what had arrived.

## What we changed

| Change | Status |
|---|---|
| A check that stops the figures when a file's fares are far from the usual (ADR-022) | Done |
| A command that takes out one file, for when no corrected file is coming | Done |
| A runbook, `runbooks/fares-look-wrong.md` | Done |

## What could still get through

- A file where fewer than half the fares are wrong.
- Mistakes smaller than five times, such as fares without tax.
- Wrong airlines, routes or passenger numbers that look normal.

Asking both suppliers to send the number of rows and the total of all fares with each file would catch most of these. This is a proposal: it needs their agreement.
