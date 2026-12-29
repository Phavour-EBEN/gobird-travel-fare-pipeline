# ADR-012: Recognise each file by its contents, and let the newest delivery of a booking win

- **Status:** Accepted
- **Date:** 2026-12-29
- **Decision owner:** Phavour-EBEN, data engineer

## Context

ADR-001 identifies a row by file name and line number. That leaves two gaps:

- **The same file under a new name** loads a second time, so the count of rows received is wrong.
- **A corrected file under the old name** is skipped as already loaded. Rafiq keeps seeing the old price, with no error.

A name cannot settle this. The files we were given have no date in their names, so the same name with new contents could be a correction or simply the next night's file.

## Decision

We calculate a fingerprint (SHA-256) from the contents of each file, and record every delivery in a ledger table: supplier, file name, fingerprint, arrival time, row count and result.

- **Contents already loaded:** the file is skipped, and the ledger says so.
- **New contents, under any name:** the file is loaded as a new delivery. Earlier deliveries are never overwritten or deleted.
- **The same booking ID in two deliveries from one supplier:** the row from the newest delivery is used, and the older one is set aside with a reason. Within one delivery, ADR-002 still decides.

A file's rows and its ledger entry are saved in one transaction, so either both are there or neither is. A raw row is now identified by its delivery and line number. Its file name is still kept.

## Alternatives considered

### Alternative A: Keep recognising files by name

- **How it would work:** the loader skips any file name it has seen before.
- **Why it is attractive:** it is already built, and loading the same file twice is safe.
- **Why rejected:** it causes both gaps above. If each night's file has the same name, it would also skip most of the new bookings.

### Alternative B: Replace everything loaded under the same name

- **How it would work:** delete the rows from that file name, then load the new file.
- **Why it is attractive:** simple, and a corrected file takes effect at once.
- **Why rejected:** if the next night's file has the same name, it would delete the previous night's bookings. It also destroys the evidence that ADR-001 keeps.

### Alternative C: Ignore files and compare every row

- **How it would work:** fingerprint each row, and load only rows not seen before.
- **Why it is attractive:** it copes with any mix of repeated and new rows.
- **Why rejected:** identical rows inside one file would be dropped on arrival, before anyone could count them (finding F-01). It also cannot say which file was received when.

## Consequences

- **What this buys:** repeated files do no harm, corrections take effect, and the ledger shows what arrived, when, and what happened to it.
- **What this costs:** the raw tables need a new key, and corrected files are stored in full beside the originals.
- **What it costs the client if I am wrong:** if a newer delivery holds a worse version of a booking, Rafiq would see the worse one. The older row is still there, so it can be put back.
- **What would make me revisit this:** a supplier putting dates or version numbers in its file names, or a supplier that reuses old booking IDs for new bookings.

## What this survives

The loader is `plugins/fare_loader.py`, and its tests are in `tests/test_fare_loader.py`.

- **The same file under a new name:** tested. No rows are added, and the ledger records the skip.
- **New contents under an old name:** tested. The new rows are added and the earlier ones stay in raw.
- **A crash halfway through a load:** tested by killing the loader partway. No rows and no "loaded" entry remain, and a retry loads the file in full.
- **The same file loaded twice at the same moment:** tested. One load succeeds and the other is recorded as skipped.
- **A rejected file:** tested. It can be tried again after the problem is fixed, because only a successful load counts as already loaded.
- **A file ten times larger:** tested once with 613,660 rows. It loaded in 15.6 seconds, against 2.7 seconds for the normal file.
- **A booking in two deliveries:** tested with made-up rows. The row from the newest delivery is kept, even when the older one has more details. The older row goes to `int_rows_set_aside`, which is built to show what changed. No real corrected file has arrived yet.
- **Not yet covered:** a corrected file that leaves a booking out. We cannot tell a cancelled booking from one that is simply not in that file, so the old row stays.
- **Not yet covered:** an old file released late. If it repeats a booking from a newer file, the late one would win. The pipeline should flag bookings whose price changes between deliveries.
