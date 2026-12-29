"""GoBird fare pipeline: every hour, load whatever new files the suppliers sent.

Each supplier has its own task, so a bad file from one does not stop the other.
The dbt stages from ADR-010 will follow these tasks.
"""

from datetime import timedelta
from pathlib import Path

import pendulum
from airflow.sdk import DAG, task
from airflow.sdk.exceptions import AirflowFailException

from fare_loader import SUPPLIERS, connect, load_new_files

DATA_FOLDER = Path("/opt/airflow/data")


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


with DAG(
    dag_id="gobird_fares",
    description="Load new supplier files every hour",
    schedule="0 * * * *",  # hourly, for nightly and hourly files alike (ADR-014)
    start_date=pendulum.datetime(2026, 9, 1, tz="Asia/Dhaka"),
    catchup=False,  # one run picks up every waiting file, so missed hours need no run
    max_active_runs=1,  # ADR-010
    tags=["gobird"],
) as dag:
    for name in SUPPLIERS:
        load.override(task_id=f"load_{name}")(name)
