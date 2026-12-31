"""GoBird fare pipeline: every hour, load new supplier files and update Rafiq's figures.

    load each supplier -> clean and match -> rehearse the figures -> publish them

Each supplier has its own task, so a bad file from one does not stop the other.
The figures are built and tested in a separate place first. If a test fails there,
Rafiq keeps the last good figures (ADR-018). At the end, each new problem is
emailed once (ADR-019). Only one run works at a time, backfills included (ADR-021).
"""

import os
from datetime import timedelta
from pathlib import Path
from urllib.parse import quote

import pendulum
from airflow.providers.smtp.hooks.smtp import SmtpHook
from airflow.providers.smtp.notifications.smtp import SmtpNotifier
from airflow.providers.standard.operators.bash import BashOperator
from airflow.providers.standard.operators.empty import EmptyOperator
from airflow.sdk import DAG, task
from airflow.sdk.exceptions import AirflowFailException

from fare_alerts import find_problems, report
from fare_loader import SUPPLIERS, connect, load_new_files
from run_turns import take_turn, turn_started

DATA_FOLDER = Path("/opt/airflow/data")
DBT_FOLDER = "/opt/airflow/dbt"
ALERTS_TO = os.environ["ALERT_TO"]  # from .env; Mailpit catches every email
AIRFLOW_URL = "http://localhost:8080"


@task.sensor(
    mode="reschedule",  # does not occupy a worker between two looks
    poke_interval=15,
    timeout=timedelta(hours=3).total_seconds(),
    retries=3,
    retry_delay=timedelta(minutes=1),
)
def wait_for_turn(ti=None, dag_run=None) -> bool:  # Airflow fills in both
    """Wait until every run that arrived earlier has finished."""
    # Not the queued ones: they cannot start while this run is waiting, so both would be stuck.
    def count_active(run_ids: list[str]) -> int:
        return ti.get_dr_count(dag_id=dag_run.dag_id, run_ids=run_ids, states=["running"])

    with connect() as conn:
        return take_turn(conn, dag_run.run_id, count_active)


# Retries are for problems that waiting can fix, such as a dropped connection.
@task(retries=3, retry_delay=timedelta(minutes=1))
def load(supplier: str, run_id: str | None = None) -> None:  # Airflow fills in run_id
    with connect() as conn:
        deliveries = load_new_files(conn, supplier, DATA_FOLDER, run_id)
    if not deliveries:
        print("No new files.")
    for d in deliveries:
        print(f"{d.file_name}: {d.status}, delivery {d.delivery_id} ({d.reason or f'{d.row_count:,} rows'})")

    rejected = [f"{d.file_name}: {d.reason}" for d in deliveries if d.status == "rejected"]
    if rejected:
        # The file will be the same in a minute, so fail now instead of retrying.
        raise AirflowFailException("Rejected " + " | ".join(rejected))


def dbt_stage(task_id: str, command: str, **options) -> BashOperator:
    """Run one dbt command. The task fails when a model or a stop-level test fails."""
    return BashOperator(
        task_id=task_id,
        # Each stage keeps its own results, so a later one does not overwrite them.
        bash_command=f"dbt {command} --target-path target/{task_id} --no-use-colors",
        cwd=DBT_FOLDER,
        retries=1,  # a failed test usually fails again, so one more try is enough
        retry_delay=timedelta(minutes=1),
        execution_timeout=timedelta(minutes=30),  # a stuck run must not block the next ones
        **options,
    )


# If this task itself fails, Airflow sends a plain email instead.
@task(
    trigger_rule="all_done",
    retries=2,
    retry_delay=timedelta(minutes=1),
    on_failure_callback=SmtpNotifier(
        smtp_conn_id="smtp_default",
        to=ALERTS_TO,
        subject="[GoBird] The alerts themselves are not working",
        html_content="The send_alerts task failed, so problems in this run may not have been reported."
                     " In Airflow, open the latest gobird_fares run and look for red tasks.",
    ),
)
def send_alerts(ti=None, dag_run=None) -> None:  # Airflow fills in both
    """Email every new problem in this run, whichever task it came from (ADR-019)."""
    states = ti.get_task_states(dag_id=dag_run.dag_id, run_ids=[dag_run.run_id])[dag_run.run_id]
    run_url = f"{AIRFLOW_URL}/dags/{dag_run.dag_id}/runs/{quote(dag_run.run_id)}"

    def send(subject: str, body: str) -> None:
        with SmtpHook(smtp_conn_id="smtp_default") as mail:
            mail.send_email_smtp(to=ALERTS_TO, subject=subject, html_content=body)
        print(f"Sent: {subject}")

    with connect() as conn:
        # Results written before this run's turn belong to another run.
        started = turn_started(conn, dag_run.run_id) or dag_run.start_date
        problems, checked = find_problems(
            conn, dag_run.run_id, started, states, Path(DBT_FOLDER) / "target", DATA_FOLDER)
        sent = report(conn, problems, checked, dag_run.run_id, run_url, send)
        # The watchman raises the alarm when no run gets this far for too long (ADR-023).
        conn.execute(
            "INSERT INTO ops.finished_runs (run_id, figures_published) VALUES (%s, %s)"
            " ON CONFLICT (run_id) DO UPDATE"
            " SET finished_at = now(), figures_published = excluded.figures_published",
            (dag_run.run_id, states.get("publish_figures") == "success"))
    print(f"{len(problems)} problems in this run, {sent} emails sent.")


with DAG(
    dag_id="gobird_fares",
    description="Load new supplier files and update the figures every hour",
    schedule="0 * * * *",  # hourly, for nightly and hourly files alike (ADR-014)
    start_date=pendulum.datetime(2026, 9, 1, tz="Asia/Dhaka"),
    catchup=False,  # one run picks up every waiting file, so missed hours need no run
    max_active_runs=1,  # does not cover backfills, see wait_for_turn
    tags=["gobird"],
) as dag:
    loads = [load.override(task_id=f"load_{name}")(name) for name in SUPPLIERS]

    turn = wait_for_turn()

    # Go on with the good files when one is rejected (ADR-018), but not without a
    # turn: the turn is the one success that is always there when files may load.
    after_loads = "all_done_min_one_success"
    clean = dbt_stage("clean_and_match", "build --exclude 'path:models/marts+'", trigger_rule=after_loads)
    rehearse = dbt_stage("rehearse_figures", "build --select path:models/marts --target rehearsal")
    publish = dbt_stage("publish_figures", "run --select path:models/marts")

    # A supplier that has gone quiet does not stop the figures.
    freshness = dbt_stage("check_freshness", "source freshness", trigger_rule=after_loads)

    turn >> loads
    [turn, *loads] >> clean >> rehearse >> publish
    [turn, *loads] >> freshness
    [turn, *loads, freshness, clean, rehearse, publish] >> send_alerts()

    # Airflow judges a run by its last tasks. Without this one, a run with a rejected
    # file would be marked as a success once the alerts are sent.
    [*loads, freshness, publish] >> EmptyOperator(task_id="everything_worked")
