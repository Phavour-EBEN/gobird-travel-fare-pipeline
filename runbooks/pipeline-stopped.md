# Runbook: the pipeline has stopped

**The alert:** `[GoBird] The pipeline has stopped`, or `[GoBird] The database cannot be reached`

## What it means

No run has finished for more than two hours, although one should finish every hour. Usually Airflow is not running. **Rafiq still sees the last good figures. They are correct, but not up to date.**

If the alert is about the database, Rafiq cannot open the figures at all until it is back. No figures are lost by that: the database keeps them on disk.

Restarting is safe. A file that was already loaded is not loaded again, and a run that was cut off continues with the step it was in.

## 1. See what is not running

In a terminal, in the project folder:

```
docker compose ps -a
```

`airflow-init` shows `Exited (0)`. That is normal. Every other service should show `Up ... (healthy)`.

- **The command itself fails:** Docker is not running. Start Docker Desktop, wait until it is ready, and try again.
- **A service shows `Exited`, `Restarting` or `unhealthy`:** go to step 2.
- **Everything is healthy:** go to step 3.

## 2. Start everything

```
docker compose up -d --wait
```

This takes two to five minutes and leaves services that already work alone. **Never use `docker compose down -v`: it deletes the database.**

If a service does not become healthy, read its last messages, with the name of the service at the end:

```
docker compose logs --tail 50 airflow-scheduler
```

If you see "no space left on device", free some disk space and repeat this step. For anything else, send the messages to the data engineer.

## 3. Check the run

Open Airflow (http://localhost:8080) and open `gobird_fares`.

- **The DAG is switched off (paused):** switch it on.
- **A run is in progress:** wait. If it was cut off, Airflow notices and repeats the step by itself, normally within a few minutes.
- **No run is in progress:** press **Trigger**. You do not need one run for every missed hour: a single run loads every waiting file.
- **A step has been running for more than 30 minutes, or `wait_for_turn` for more than an hour:** open the oldest unfinished run and mark it as failed. The next run then gets its turn.

A run takes about three minutes, or six with a very large file.

## 4. Check that it worked

- All boxes of the newest run are green.
- The email `[GoBird] The pipeline works again` arrives in Mailpit (http://localhost:8025) within about five minutes.
- This command shows a time within the last few minutes, and `t` under `figures_published`:

  ```
  docker compose exec postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select * from ops.finished_runs order by finished_at desc limit 1"'
  ```

Rafiq can see the same in `mart.how_up_to_date`: both suppliers should no longer say `OLD`.

If it was after 06:00, tell Rafiq when the figures were updated. Add a line to `incident_log.md`.
