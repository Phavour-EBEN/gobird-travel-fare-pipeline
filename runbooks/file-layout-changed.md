# Runbook: a supplier changed its file

**The alert is one of these:**

- `[GoBird] File rejected: …`, with `missing columns` or `unexpected columns` in the text
- `[GoBird] Test failed: file_values_are_understood`

## What it means

| Alert | What changed | What Rafiq sees |
|---|---|---|
| File rejected | The column names | This supplier's new bookings are missing. The other supplier's are up to date |
| `file_values_are_understood` | What is written inside a column, such as the way dates are written | The last good figures, for **both** suppliers. They are correct, but not up to date |

You have time to do this properly. Do not edit the supplier's file, and do not switch the check off to make the run green.

## 1. Find out what changed

**File rejected:** the email names the columns. A missing column together with an unexpected one is usually the same column with a new name.

**Test failed:** the email ends with lines like this:

> supplier: consolidator_b, file_name: fares_consolidator_b_2026-09-13.csv, **delivery_id: 22**, **column_name: booking date**, **example: 2026/09/13**, not_understood: 150 of 150

Write down the file name, the `delivery_id`, the column and the example. The email shows five lines at most. To see all of them, run this in a terminal, in the project folder:

```
docker compose exec postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select file_name, delivery_id, column_name, example, not_understood, written_values from intermediate.int_file_readability where is_too_many"'
```

## 2. Tell people

- **The supplier:** give the file name, the column and the example. Ask one question: **is this a mistake, or the new way for all files from now on?**
- **Rafiq, if the file was rejected:** "The new bookings from [supplier] are missing this morning, because their file has changed. The other supplier's are up to date. We expect the rest by [time]."
- **Rafiq, if the test failed:** "This morning's figures are not updated, because a file from [supplier] has changed. The figures you see are correct up to [last good day]. We expect the new ones by [time]."

## 3. Recover

**It was a mistake, and a corrected file arrives.** Check that it has the same booking IDs, and put it in the `data` folder.

- If the first file was **rejected**, also move it to a folder named `withdrawn` next to `data`. Otherwise it is tried again, and rejected again, in every run.
- If the **test failed**, you can leave the first file where it is. For each booking, the newest file is used.

**It is the new way from now on.** Ask the data engineer to teach it to the pipeline. The supplier does not have to send anything again: the next run reads the same file or rows with the new rules.

| What changed | Where to add it |
|---|---|
| A column name | The raw table (`sql/raw_tables.sql`), the supplier's column list in `plugins/fare_loader.py`, its staging model, and `int_written_values.sql` |
| How dates or amounts are written | `dbt/macros/read_values.sql`, with an example in the tests |
| Passengers or cabins | The supplier's staging model in `dbt/models/staging` |
| A currency | A new way to write taka: the staging model. A new currency: first agree on an exchange rate (ADR-005) |
| A city or airline name | `dbt/seeds/city_names.csv`, `airports.csv` or `airlines.csv` |

**Nobody can fix it soon, and the test failed.** Take the file out, so that the other bookings can be published:

1. Move the file from the `data` folder to the `withdrawn` folder. Do not delete it.
2. In a terminal, in the project folder, run this with your own number and reason:

   ```
   docker compose exec airflow-scheduler python plugins/withdraw_file.py 22 "dates are written in a new way"
   ```

   It should answer `Withdrew fares_consolidator_b_2026-09-13.csv: 150 rows.` If it says `Nothing was changed`, it also says why.
3. Tell Rafiq that this file's bookings are missing until it is put back.

## 4. Start a run

The next run starts by itself on the hour. To start one now, open Airflow (http://localhost:8080), open `gobird_fares` and press **Trigger**. It takes about three minutes.

## 5. Check that it worked

- Every box of the new run is green in Airflow.
- No new email about this file arrived in Mailpit (http://localhost:8025).
- The supplier's last booking date is the day of the file, unless you withdrew it. This command shows it:

  ```
  docker compose exec postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select supplier, status, last_booking_date from mart.how_up_to_date"'
  ```

  Look at the date, not only at the status. `Up to date` only means that a file arrived recently and figures were published recently.

Then tell Rafiq that the figures are up to date, and add a line to `incident_log.md`.
