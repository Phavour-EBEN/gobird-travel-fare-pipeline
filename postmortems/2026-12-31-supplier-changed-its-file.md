# Post-mortem: a supplier changed how it writes dates

**Type:** practice drill, run in a separate copy of the database. Rafiq's real figures were never affected.
**Date:** 31 December 2026. All times are UTC.

## Summary

We changed consolidator B's nightly file in two ways. When a column had a new name, the file was rejected and an email said why. When the columns stayed the same but the dates were written differently, the file went through: 150 bookings were published without a date, and no email mentioned it. A new check now stops the figures when too much of a file cannot be understood, and the same change was caught when we repeated it.

## Impact on Rafiq's numbers

| | Before | With the changed dates |
|---|---:|---:|
| B's bookings | 2,531 | 2,681 |
| B's bookings without a booking date | 0 | 150 |
| B's bookings without a travel date | 86 | 236 |
| B's average fare | 63,135 taka | 63,349 taka |
| B's last booking date | 5 September | 5 September |

The average itself was right, because the fares were fine. But the new bookings were missing from every day and from the right season. If B had kept writing dates this way, its daily figures would have stopped at 5 September while the total kept growing. `how_up_to_date` still said "Up to date", because a file had arrived.

## Timeline

| Time | What happened |
|---|---|
| About 12:00 | A file arrives with `grand_total` renamed to `total_amount` |
| 12:01 | It is rejected, and an email is sent. A's figures are still published |
| 12:02 | A file with dates such as `2026/09/12` is loaded and published. The run is green. The only email is about the small size of the file |
| 12:40 | A corrected file has been loaded, and all bookings have a booking date again |
| 12:40 | With the new check in place, the next night's file arrives with the same change |
| 12:42 | The figures are stopped. An email names the file, the columns and an example |
| 12:44 | A corrected file has been loaded, and the new figures are published |
| 12:47 | Two more changed files are stopped: one with the currency written as `Tk`, and one with only two bookings. Both were then withdrawn by hand |

## Root cause

When we cannot read a value, we leave it empty and carry on. That is right for one bad row, but nothing counted how many there were. A whole column of unreadable dates looked the same as a column of missing dates.

## Why the pipeline did not catch it

- The loader checks the names of the columns, not what is written in them.
- One test did look for values that we could not read, but only for passengers, base fare and total.
- The tests for dates only used examples that we had written ourselves, not the rows that arrived.

## What went well

- The renamed column was caught at once, and it did not hold back the other supplier.
- The corrected file replaced all 150 bookings, and nothing was counted twice.
- The supplier's original text was still in the raw tables, so we could see exactly what had changed.

## What we changed

| Change | Status |
|---|---|
| A check that stops the figures when more than 5% of a column cannot be understood (ADR-024) | Done |
| The warning about unreadable values now covers dates, taxes and fees too | Done |
| Warning emails now say "On its own, this does not stop the figures", because another check may have stopped them | Done |
| A runbook, `runbooks/file-layout-changed.md` | Done |

## What could still get through

- **A value that can still be read, but means something else.** If B wrote `05/06/2026` for 6 May instead of 5 June, we would read the wrong date.
- **A column that is suddenly blank.** Blanks are normal in some columns, so they are not counted as unreadable.

Asking both suppliers to tell us before they change their files would help with both. This is a proposal: it needs their agreement.
