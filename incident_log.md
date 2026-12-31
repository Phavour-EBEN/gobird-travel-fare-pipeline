# Incident log

Newest first. Times are UTC. "Drill" means that it was done on purpose, in a separate copy of the database.

| When | What failed | When we knew | What Rafiq would have seen | What we did | More |
|---|---|---|---|---|---|
| 31 Dec 2026, 11:07 (drill) | The same kind of file as below, after the fix | 11:10, from the alert email | The last good figures, not updated | Loaded a corrected file. The figures were up to date at 11:11 | [Runbook](runbooks/fares-look-wrong.md) |
| 31 Dec 2026, 10:41 (drill) | A file from A with fares in paisa was published | Only by looking at the figures. No alert was sent | An average fare of 67,652 taka instead of 54,812 | Loaded a corrected file, then added a check that stops such files | [Post-mortem](postmortems/2026-12-31-fares-in-paisa.md) |
