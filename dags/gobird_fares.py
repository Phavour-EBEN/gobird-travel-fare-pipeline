"""GoBird fare pipeline: every hour, load new supplier files and update Rafiq's figures.

    load each supplier -> clean and match -> rehearse the figures -> publish them

Each supplier has its own task, so a bad file from one does not stop the other.
The figures are built and tested in a separate place first. If a test fails there,
Rafiq keeps the last good figures (ADR-018).
"""

from datetime import timedelta
from pathlib import Path

import pendulum
from airflow.providers.standard.operators.bash import BashOperator
from airflow.providers.standard.operators.empty import EmptyOperator
from airflow.sdk import DAG, task
from airflow.sdk.exceptions import AirflowFailException

from fare_loader import SUPPLIERS, connect, load_new_files

DATA_FOLDER = Path("/opt/airflow/data")
DBT_FOLDER = "/opt/airflow/dbt"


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


with DAG(
    dag_id="gobird_fares",
    description="Load new supplier files and update the figures every hour",
    schedule="0 * * * *",  # hourly, for nightly and hourly files alike (ADR-014)
    start_date=pendulum.datetime(2026, 9, 1, tz="Asia/Dhaka"),
    catchup=False,  # one run picks up every waiting file, so missed hours need no run
    max_active_runs=1,  # ADR-010
    tags=["gobird"],
) as dag:
    loads = [load.override(task_id=f"load_{name}")(name) for name in SUPPLIERS]

    clean = dbt_stage(
        "clean_and_match",
        "build --exclude 'path:models/marts+'",
        trigger_rule="all_done",  # go on with the good files when one is rejected (ADR-018)
    )
    rehearse = dbt_stage("rehearse_figures", "build --select path:models/marts --target rehearsal")
    publish = dbt_stage("publish_figures", "run --select path:models/marts")

    loads >> clean >> rehearse >> publish

    # Airflow judges a run by its last tasks. Without this one, a run with a rejected
    # file would be marked as a success once the figures are published.
    loads >> EmptyOperator(task_id="every_file_loaded")
