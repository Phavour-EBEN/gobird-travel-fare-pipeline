# Incident log

Newest first. Times are UTC. "Drill" means that it was done on purpose, in a separate copy of the database.

| When | What failed | When we knew | What Rafiq would have seen | What we did | More |
|---|---|---|---|---|---|
| 31 Dec 2026, 12:40 (drill) | The same change of dates as below, after the fix | 12:42, from the alert email | The last good figures, not updated | Loaded a corrected file. The figures were up to date at 12:44 | [Runbook](runbooks/file-layout-changed.md) |
| 31 Dec 2026, 12:02 (drill) | A file from B with dates written in a new way was published | Only by looking at the figures. No alert mentioned the dates | 150 bookings from B without a date | Loaded a corrected file, then added a check that stops such files | [Post-mortem](postmortems/2026-12-31-supplier-changed-its-file.md) |
| 31 Dec 2026, 12:01 (drill) | A file from B with a renamed column was rejected | 12:01, from the alert email | B's new bookings missing. A's figures up to date | Took the file out and loaded a corrected one | [Runbook](runbooks/file-layout-changed.md) |
| 31 Dec 2026, 11:38 (drill) | Airflow was stopped again, with the watchman in place | 11:41, from the watchman's email | The last good figures, not updated | Started Airflow. A run had finished at 11:43 | [Runbook](runbooks/pipeline-stopped.md) |
| 31 Dec 2026, 11:23 and 11:29 (drill) | Airflow was stopped by force in the middle of a run | Only because we were watching. No alert was sent | Correct figures, without any sign that they were getting old | Started Airflow, and the runs finished by themselves. Then added a watchman | [Post-mortem](postmortems/2026-12-31-run-died-halfway.md) |
| 31 Dec 2026, 11:07 (drill) | The same kind of file as below, after the fix | 11:10, from the alert email | The last good figures, not updated | Loaded a corrected file. The figures were up to date at 11:11 | [Runbook](runbooks/fares-look-wrong.md) |
| 31 Dec 2026, 10:41 (drill) | A file from A with fares in paisa was published | Only by looking at the figures. No alert was sent | An average fare of 67,652 taka instead of 54,812 | Loaded a corrected file, then added a check that stops such files | [Post-mortem](postmortems/2026-12-31-fares-in-paisa.md) |
