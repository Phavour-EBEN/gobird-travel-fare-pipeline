"""Take a loaded file out of the figures, when no corrected file is coming (ADR-022).

Move the file out of the data folder first, or the next run would load it again:

    python /opt/airflow/plugins/withdraw_file.py 15 "fares are in dollars"

15 is the delivery_id from the alert email. The figures follow at the next run.
To undo it, put the file back in the data folder.
"""

import argparse
import sys
from pathlib import Path

import psycopg
from psycopg import sql

from fare_loader import SUPPLIERS, connect, fingerprint


class CannotWithdraw(Exception):
    """Nothing was changed."""


def withdraw(conn: psycopg.Connection, delivery_id: int, reason: str, folder: Path) -> tuple[str, int]:
    """Remove a file's rows and record why. Return its name and the number of rows."""
    with conn.transaction():
        found = conn.execute(
            "SELECT supplier, file_name, fingerprint, status FROM raw.file_deliveries"
            " WHERE delivery_id = %s FOR UPDATE", (delivery_id,)).fetchone()
        if not found or found[3] != "loaded":
            raise CannotWithdraw(f"Delivery {delivery_id} is not a loaded file.")
        supplier, name, contents, _ = found
        for path in folder.glob(SUPPLIERS[supplier].file_pattern):
            if fingerprint(path) == contents:
                raise CannotWithdraw(f"{path.name} is still in {folder}. Move it out first.")
        rows = conn.execute(
            sql.SQL("DELETE FROM {} WHERE _delivery_id = %s").format(
                sql.Identifier("raw", SUPPLIERS[supplier].table)), (delivery_id,)).rowcount
        conn.execute(
            "UPDATE raw.file_deliveries SET status = 'rejected', row_count = NULL, reason = %s"
            " WHERE delivery_id = %s", (f"withdrawn by hand: {reason}", delivery_id))
    return name, rows


def main() -> int:
    parser = argparse.ArgumentParser(description="Take a loaded file out of the figures.")
    parser.add_argument("delivery_id", type=int)
    parser.add_argument("reason")
    parser.add_argument("--folder", type=Path, default=Path("/opt/airflow/data"))
    args = parser.parse_args()
    try:
        with connect() as conn:
            name, rows = withdraw(conn, args.delivery_id, args.reason, args.folder)
    except CannotWithdraw as problem:
        print(f"Nothing was changed. {problem}")
        return 1
    print(f"Withdrew {name}: {rows:,} rows. The figures follow at the next run.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
