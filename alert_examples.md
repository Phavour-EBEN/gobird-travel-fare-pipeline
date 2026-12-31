# Alert examples

One real email of each kind, copied from the mail catcher. All times are UTC. The first, second and fourth come from the incident drills, and the third from the real pipeline.

Every email answers the same questions: what broke, what it does to the figures, and what to look at first. Each problem is emailed once (ADR-019).

## 1. A failed task

Sent on 31 December 2026 at 12:01. A supplier's file had a renamed column, so the task that loads it failed.

> **Subject:** [GoBird] File rejected: fares_consolidator_b_2026-09-12.csv
>
> **What broke:** fares_consolidator_b_2026-09-12.csv from consolidator_b was not loaded: missing columns: grand_total; unexpected columns: total_amount.
>
> **Effect on the figures:** None of its bookings are in the figures. Files from the other supplier are not affected.
>
> **Look at this first:** Open data/fares_consolidator_b_2026-09-12.csv and look at the place named above. Ask the supplier for a corrected file, put it in the data folder and remove this one. The next hourly run loads it.
>
> Task: load_consolidator_b
>
> Run: layout_renamed

## 2. A failing test

Sent on 31 December 2026 at 12:47. One file had its currency written in a new way, and another had its dates written in a new way. The figures were not published.

> **Subject:** [GoBird] Test failed: file_values_are_understood
>
> **What broke:** Stops the figures when more than 5% of the values in one column of a file cannot be understood, such as dates written in a new way. The supplier has probably changed its file. Fewer than 3 such values only give a warning, unless they are all that the file has in that column (ADR-024). What to do: runbooks/file-layout-changed.md.
>
> **Effect on the figures:** Rafiq's figures were not updated. The last good ones are still in place.
>
> **Look at this first:** Read dbt/tests/file_values_are_understood.sql, then look at the rows below.
>
> **Found 3, for example:**
>
> - supplier: consolidator_b, file_name: fares_consolidator_b_2026-09-14.csv, delivery_id: 24, column_name: currency, example: Tk, not_understood: 150 of 150
> - supplier: consolidator_b, file_name: fares_consolidator_b_2026-09-14T01.csv, delivery_id: 25, column_name: booking date, example: 2026/09/14, not_understood: 2 of 2
> - supplier: consolidator_b, file_name: fares_consolidator_b_2026-09-14T01.csv, delivery_id: 25, column_name: travel date, example: 2026/10/05, not_understood: 2 of 2
>
> Task: clean_and_match
>
> Run: layout_tk_tiny

## 3. A supplier that has gone quiet

Sent on 31 December 2026 at 19:01, by the real pipeline. No new file had arrived for 50 hours. The figures were still published.

> **Subject:** [GoBird] No new data: fares_consolidator_a
>
> **What broke:** Nothing new has been loaded into raw.fares_consolidator_a for 50 hours. The last rows arrived on 29 December 2026 at 16:35 UTC.
>
> **Effect on the figures:** The figures are still correct, but this supplier's newest bookings are missing.
>
> **Look at this first:** Look in the data folder for a new fares_consolidator_a file. If there is none, ask the supplier whether it was sent. If there is one, check its name and the load task's log.
>
> Task: check_freshness
>
> Run: scheduled__2026-12-31T19:00:00+00:00

## 4. The pipeline itself has stopped

Sent on 31 December 2026 at 11:41, in the second drill. It comes from the watchman, a small program outside Airflow, because Airflow cannot report that it is off (ADR-023).

> **Subject:** [GoBird] The pipeline has stopped
>
> **What broke:** No run has finished since 31 December 2026 at 11:38 UTC. A run should finish every hour.
>
> **What Rafiq sees:** the last good figures. They are correct, but not up to date.
>
> **Look at this first:** follow runbooks/pipeline-stopped.md in the project folder. It starts with 'docker compose ps', which shows what is not running.
