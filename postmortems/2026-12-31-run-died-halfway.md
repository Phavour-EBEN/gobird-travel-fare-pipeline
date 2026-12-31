# Post-mortem: a run died halfway, and nobody was told

**Type:** practice drill, run in a separate copy of the database. Rafiq's real figures were never affected.
**Date:** 31 December 2026. All times are UTC.

## Summary

We stopped Airflow by force while a run was cleaning the bookings, and again while a run was publishing the figures. Both times the run finished by itself after Airflow was started again, and no booking was lost or counted twice. But no email was sent about either stop. If nobody had started Airflow again, nobody would have known. A small program outside Airflow now raises the alarm.

## Impact on Rafiq's numbers

None were wrong. While Airflow was down, Rafiq would have seen the last good figures, without any sign that they were getting old.

| | Before | While stopped | After recovery |
|---|---:|---:|---:|
| Bookings, first stop (while cleaning) | 64,117 | 64,117 | 64,267 |
| Bookings, second stop (while publishing) | 64,267 | 64,417 | 64,417 |

Each new file held 150 bookings, and each was loaded once.

## Timeline

| Time | What happened |
|---|---|
| 11:23:06 | A run starts and loads a new file |
| 11:23:37 | Airflow is stopped by force during `clean_and_match` |
| 11:25:08 | Airflow is started again |
| 11:25:25 | Airflow has noticed the lost step and starts it again |
| 11:26:39 | The run finishes, and the new figures are published |
| 11:29:12 | Second stop, just after the last table was saved in `publish_figures` |
| 11:29:55 | Airflow is started again |
| 11:30:34 | The run has finished. All tables agree on 64,417 bookings |
| | **Until here, no email about either stop** |
| 11:38:41 | With the watchman in place, Airflow is stopped again |
| 11:41:41 | The watchman sends `The pipeline has stopped`. Its limit was set to three minutes for the drill |
| 11:42:11 | Airflow is started again |
| 11:44:41 | A run has finished, and the watchman sends `The pipeline works again` |

## Root cause

Every alert was sent by Airflow, so Airflow could not report that it was not running itself. No email meant two things: "no problems", or "nobody is looking".

This was not only a drill risk. The night before, all services had been off for nine hours, and we noticed only by chance.

## What went well

- A file and its entry in the ledger are saved together, so the restarted run knew that the file was already loaded.
- Airflow repeated only the step that was cut off.
- Repeating a step gives the same result, so nothing had to be cleaned up by hand.

## What we changed

| Change | Status |
|---|---|
| A watchman outside Airflow, which sends an email when no run has finished for two hours (ADR-023) | Done |
| A runbook, `runbooks/pipeline-stopped.md` | Done |
| A table that shows Rafiq how old the figures are, `mart.how_up_to_date` | Done |

## What we did not test

- **A stop in the middle of publishing,** when only some of the final tables are new. We tried, but publishing takes only about two seconds. The repeated step would build all of them again.
- **The database stopping by force.** Rafiq's real figures are in the same database server, so we left it running.
- **The whole computer being off.** The watchman is then off too.
