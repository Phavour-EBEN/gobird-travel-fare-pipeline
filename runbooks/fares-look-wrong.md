# Runbook: a file's fares look wrong

**The alert:** `[GoBird] Test failed: file_fares_are_believable`

## What it means

A supplier's file has fares far above or below the usual for the same cities and cabin, for example in paisa or dollars instead of taka. Nothing new has been published. **Rafiq still sees the last good figures. They are correct, but not up to date**, for both suppliers.

You have time to do this properly. Do not switch the check off to make the run green.

## 1. Find the file

The email ends with a line like this:

> supplier: consolidator_a, file_name: fares_consolidator_a_2026-09-09.csv, **delivery_id: 13**, fares: 150, **times_the_usual_fare: 99.431**

Write down the file name and the `delivery_id`. The last number is a clue to the cause:

| Times the usual fare | Likely cause |
|---|---|
| About 100 | Paisa instead of taka |
| About 0.01 | Dollars or another foreign currency instead of taka |
| Anything else | Open the file in the `data` folder and compare a few fares with an older file |

If the email lists several files, do the steps below for each one.

## 2. Tell people

- **The supplier:** give the file name and one example booking, and ask for a corrected file with the **same booking IDs**.
- **Rafiq:** "This morning's figures are not updated, because a file from [supplier] has wrong fares. The figures you see are correct up to [last good day]. We expect the new ones by [time]."

## 3. Recover

**If a corrected file arrives,** put it in the `data` folder. You do not have to remove the wrong one: for each booking, the newest file is used.

**If no corrected file is coming soon,** take the wrong file out, so that the other bookings can be published:

1. Move the file from the `data` folder to a folder named `withdrawn` next to it. Do not delete it.
2. In a terminal, in the project folder, run this with your own number and reason:

   ```
   docker compose exec airflow-scheduler python plugins/withdraw_file.py 13 "fares are in paisa"
   ```

   It should answer `Withdrew fares_consolidator_a_2026-09-09.csv: 150 rows.` If it says `Nothing was changed`, it also says why.
3. Tell Rafiq that this file's bookings are missing until the supplier replaces it.

**If the supplier says the fares are right,** do not withdraw the file. Ask the data engineer to look at the limits in ADR-022.

## 4. Start a run

The next run starts by itself on the hour. To start one now, open Airflow (http://localhost:8080), open `gobird_fares` and press **Trigger**. It takes about three minutes.

## 5. Check that it worked

- Every box of the new run is green in Airflow.
- No new `file_fares_are_believable` email arrived in Mailpit (http://localhost:8025).
- The overall average is close to what it was before, about 54,800 taka in December 2026. This command shows it:

  ```
  docker compose exec postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select round(sum(total_fare) / sum(bookings_with_fare), 2) as average, sum(bookings) as bookings, max(booking_date) as last_day from mart.airline_fares_by_day"'
  ```

Then tell Rafiq that the figures are up to date, and add a line to `incident_log.md`.
