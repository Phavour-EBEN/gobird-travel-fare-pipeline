# GoBird Travel: the fare pipeline (Airflow 3 + dbt + PostgreSQL 16 + Mailpit)

Every hour, this pipeline loads new files from two fare suppliers, cleans them, and updates
three figures: the average fare by airline, the most popular routes, and fares by season.

## Where to find what

| You want | Look at |
|---|---|
| The short version, for Rafiq | `client_memo.md` |
| What was wrong in the files, and how the rows add up | `data_findings.md`, with the queries in `analysis/` |
| Why it was built this way | `decisions/`, and `etl_vs_elt_memo.md` on cleaning after storing |
| How it copes with hourly, large and late files | `change_request.md` |
| What to do when an alert arrives | `runbooks/`, with real emails in `alert_examples.md` |
| What went wrong in the drills | `incident_log.md` and `postmortems/` |
| The improvement beyond the brief | `improvement.md` |
| The meaning of every table and column, and the path from file to figure | The page in `docs/`. GitHub shows only its code, so download it and open it in a browser |

## From nothing to the first figures

1. Install Docker Desktop and Git, and start Docker.
2. Get the project:

   ```bash
   git clone https://github.com/Phavour-EBEN/gobird-travel-fare-pipeline.git
   cd gobird-travel-fare-pipeline
   ```

3. Make a folder called `data` and put the two supplier files in it. They are not on GitHub.
   Their names must start with `fares_consolidator_a` and `fares_consolidator_b`.
4. Start everything. On Windows, use Git Bash:

   ```bash
   bash scripts/start.sh
   ```

The script makes `.env` with new random passwords, starts all services, creates our tables,
switches the pipeline on, and waits for the first figures. With the two original files it
should end with an average fare of 54,818 taka. It can be run again at any time (ADR-029).

The figures are in the `mart` schema. Read `mart.how_up_to_date` first:

```bash
docker compose exec postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "select * from mart.how_up_to_date"'
```

The sections below explain the same steps one by one, for anyone who wants to do them by hand.

| Service | What it is | Where |
|---|---|---|
| `postgres` | PostgreSQL 16. Database `airflow` (Airflow metadata, ignore it) and database `gobird` (your warehouse, with empty `raw`, `staging`, `mart` schemas) | `localhost:${POSTGRES_PORT}` |
| `airflow-apiserver` | Airflow 3.3.2 UI and REST API | http://localhost:8080 |
| `airflow-scheduler`, `airflow-dag-processor`, `airflow-triggerer` | The rest of Airflow 3 (LocalExecutor, so no worker or Redis) | - |
| `mailpit` | Local mail catcher: every alert the pipeline sends lands here, nothing leaves your machine | http://localhost:8025 |
| `watchman` | Sends an email when no pipeline run has finished for two hours, even when Airflow is down | - |
| `airflow-init` | Runs once: migrates the metadata DB and creates your admin user | - |

## What's in the folder

- `docker-compose.yml`: the stack. It holds no passwords; everything secret comes from `.env`.
- `Dockerfile`: `apache/airflow:3.3.2-python3.12` plus dbt-core 1.11.15 and dbt-postgres 1.11.0 in a **separate virtualenv**, `/opt/dbt-venv`.
- `.env.example`: copy to `.env` and fill in.
- `init-db.sql`: creates the `airflow` database and the `raw`, `staging`, `mart` schemas in `gobird`.
- `data/`: the two consolidator files. Don't edit them.

## One-time setup, by hand

```bash
cp .env.example .env        # fill in every blank value; never commit .env
```

Generate the three secrets `.env` asks for (any machine with Python):

```bash
python -c "import secrets; print(secrets.token_urlsafe(32))"   # JWT secret, API secret key
python -c "import base64, os; print(base64.urlsafe_b64encode(os.urandom(32)).decode())"   # Fernet key
```

On Linux, also run `echo "AIRFLOW_UID=$(id -u)" >> .env` so files Airflow writes are yours.

Then build and initialise, once:

```bash
docker compose build              # a few minutes the first time
docker compose up airflow-init    # wait for "init complete", exit code 0
```

## Normal start-up

```bash
docker compose up -d
docker compose ps                 # wait until every service shows (healthy)
```

Airflow is slow to start: allow two to five minutes on a laptop before every
service reports healthy. Log in at http://localhost:8080 with the admin user
and password from `.env`. Open http://localhost:8025 to see alert emails.

Airflow keeps a new pipeline off. The first time, switch on `gobird_fares` there, or it never runs.

Stop with `docker compose down`. `docker compose down -v` also deletes the
database volume: you'll lose the warehouse and must run `airflow-init` again.

## Where your work goes

Create these folders next to `docker-compose.yml` (they are mounted into Airflow):

- `dags/`: your DAG files -> `/opt/airflow/dags`
- `dbt/`: your dbt project **and** `profiles.yml` -> `/opt/airflow/dbt` (`DBT_PROFILES_DIR` points here)
- `data/` -> `/opt/airflow/data` (drop new consolidator files here)
- `logs/`, `plugins/`: Airflow's own. Airflow reads `plugins/` only when it starts, so after
  changing a file there run `docker compose restart airflow-scheduler airflow-dag-processor airflow-triggerer airflow-apiserver`

## Creating our tables

`scripts/start.sh` does this. By hand: after the first start, and when a new table is added in `sql/`, run this from
the project folder in Git Bash. Tables that already exist are left alone:

```bash
for f in raw_tables alerts_table run_turns_table finished_runs_table; do
  docker compose exec -T postgres sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < sql/$f.sql
done
```

## Changing our own lists

Airlines, airports, city spellings and holiday dates are in `dbt/seeds/`. Edit the
file and commit it; the next run uses it for all figures, old bookings included.
The earlier version is kept in the `history` schema with the dates it was in use
(ADR-025). `docker compose down -v` deletes that history, and it cannot be rebuilt.

## Explaining the figures to someone else

This makes one web page with a description of every table and column, and a map from
the suppliers' files to each figure. Run it in Git Bash while Airflow is running:

```bash
bash scripts/make_docs.sh
```

The page is saved in `docs/`, with today's date in its name. It opens in any browser, so
you can send it to Rafiq's analyst. When the dbt project changes, make a new one and replace
the old one in Git (ADR-026).

## Calling dbt from Airflow

dbt lives in its own virtualenv so its dependencies never mix with Airflow's.
Airflow doesn't import dbt; tasks run the `dbt` executable as a separate
process. `dbt` on the PATH points to `/opt/dbt-venv/bin/dbt`:

```python
from airflow.providers.standard.operators.bash import BashOperator

dbt_build = BashOperator(
    task_id="dbt_build",
    bash_command="dbt build --project-dir /opt/airflow/dbt",
)
```

Your `profiles.yml` should read the connection from the environment, never from literals:

```yaml
gobird:
  target: dev
  outputs:
    dev:
      type: postgres
      host: "{{ env_var('GOBIRD_DB_HOST') }}"
      port: "{{ env_var('GOBIRD_DB_PORT') | int }}"
      dbname: "{{ env_var('GOBIRD_DB_NAME') }}"
      user: "{{ env_var('GOBIRD_DB_USER') }}"
      password: "{{ env_var('GOBIRD_DB_PASSWORD') }}"
      schema: staging
      threads: 4
```

To try dbt by hand: `docker compose exec airflow-scheduler dbt --version`.

## Sending alerts

Airflow's SMTP settings and the `smtp_default` connection already point at
Mailpit. Use the SMTP provider's `SmtpNotifier` (for example as
`on_failure_callback`) or `EmailOperator` with `conn_id="smtp_default"`.
`ALERT_TO` in `.env` is the address to send to. Check the current Airflow 3
docs on notifiers for the exact arguments.
