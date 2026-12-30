"""Copy supplier files into their raw tables, unchanged, and record each delivery.

The gobird_fares DAG calls load_new_files. To load one file by hand:

    python /opt/airflow/plugins/fare_loader.py consolidator_a /opt/airflow/data/fares_consolidator_a.csv

A file is recognised by its contents, not its name (ADR-012). It ends up:
  loaded    new contents: every row is saved, or none of them
  skipped   the same contents were loaded before
  rejected  the file cannot be read as this supplier's layout; no row is saved
"""

import argparse
import csv
import hashlib
import os
import sys
import time
from collections.abc import Iterator
from dataclasses import dataclass
from pathlib import Path

import psycopg
from psycopg import sql


@dataclass(frozen=True)
class Supplier:
    table: str
    columns: tuple[str, ...]

    @property
    def file_pattern(self) -> str:
        return f"{self.table}*.csv"


# To add a supplier: create its raw table, then describe its file here.
SUPPLIERS = {
    "consolidator_a": Supplier(
        "fares_consolidator_a",
        ("booking_id", "booking_date", "airline_code", "airline_name", "origin_city",
         "destination_city", "depart_date", "return_date", "cabin_class", "base_fare",
         "taxes", "surcharges", "total_fare", "currency", "passengers", "channel"),
    ),
    "consolidator_b": Supplier(
        "fares_consolidator_b",
        ("ref", "txn_dt", "carrier", "from", "to", "out_date", "in_date",
         "class_of_service", "fare_amount", "tax_amount", "fee_amount", "grand_total",
         "ccy", "pax", "source"),
    ),
}


@dataclass(frozen=True)
class Delivery:
    delivery_id: int
    file_name: str
    status: str
    row_count: int | None = None
    reason: str | None = None


class RejectedFile(Exception):
    """The file itself is wrong, so trying again will not help."""


def connect() -> psycopg.Connection:
    """Open the warehouse, using the settings that come from .env."""
    return psycopg.connect(
        host=os.environ["GOBIRD_DB_HOST"],
        port=os.environ["GOBIRD_DB_PORT"],
        dbname=os.environ["GOBIRD_DB_NAME"],
        user=os.environ["GOBIRD_DB_USER"],
        password=os.environ["GOBIRD_DB_PASSWORD"],
        autocommit=True,  # load_file opens its own transactions
    )


def fingerprint(path: Path) -> str:
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def check_header(header: list[str], expected: tuple[str, ...]) -> None:
    """Accept the expected columns in any order, and nothing else."""
    problems = []
    if missing := [c for c in expected if c not in header]:
        problems.append(f"missing columns: {', '.join(missing)}")
    if unexpected := [c for c in header if c not in expected]:
        problems.append(f"unexpected columns: {', '.join(unexpected)}")
    if len(set(header)) < len(header):
        problems.append("a column name appears twice")
    if problems:
        raise RejectedFile("; ".join(problems))


def read_file(path: Path, expected: tuple[str, ...]) -> Iterator[tuple[int, list[str]]]:
    """Yield the header, then each row, with the line of the file it starts on."""
    with path.open(encoding="utf-8-sig", newline="") as file:
        reader = csv.reader(file, strict=True)
        header = None
        line = 1
        try:
            for row in reader:
                if not row:  # a blank line holds no data
                    pass
                elif header is None:
                    check_header(row, expected)
                    header = row
                    yield line, row
                elif len(row) != len(header):
                    raise RejectedFile(
                        f"line {line} has {len(row)} values, expected {len(header)}")
                else:
                    yield line, row
                line = reader.line_num + 1
        except csv.Error as error:
            raise RejectedFile(f"cannot be read as CSV near line {line}: {error}") from error
        except UnicodeDecodeError as error:
            raise RejectedFile(f"is not UTF-8 text, after line {line}") from error
    if header is None:
        raise RejectedFile("the file is empty")


def copy_rows(conn: psycopg.Connection, supplier: Supplier, path: Path, delivery_id: int) -> int:
    rows = read_file(path, supplier.columns)
    _, header = next(rows)
    # Values are matched to columns by name, so the order in the file is free.
    columns = [*header, "_delivery_id", "_file_name", "_line_number"]
    statement = sql.SQL("COPY {} ({}) FROM STDIN").format(
        sql.Identifier("raw", supplier.table),
        sql.SQL(", ").join(map(sql.Identifier, columns)),
    )
    count = 0
    with conn.cursor() as cursor, cursor.copy(statement) as copy:
        for line, row in rows:
            copy.write_row((*row, delivery_id, path.name, line))
            count += 1
    if count == 0:
        raise RejectedFile("the file has a header but no rows")
    return count


def load_file(conn: psycopg.Connection, supplier_name: str, path: Path,
              run_id: str | None = None) -> Delivery:
    """Load one file. The connection must be in autocommit mode, as connect() returns."""
    supplier = SUPPLIERS[supplier_name]
    contents = fingerprint(path)
    delivery = (supplier_name, path.name, contents, run_id)

    def record(status: str, reason: str) -> Delivery:
        delivery_id = conn.execute(
            "INSERT INTO raw.file_deliveries (supplier, file_name, fingerprint, run_id, status, reason)"
            " VALUES (%s, %s, %s, %s, %s, %s) RETURNING delivery_id",
            (*delivery, status, reason),
        ).fetchone()[0]
        return Delivery(delivery_id, path.name, status, reason=reason)

    try:
        # The rows and their ledger entry are saved together or not at all.
        with conn.transaction():
            # If these contents were loaded before, the unique index stops this
            # insert. If they are being loaded right now, it waits for the answer.
            claimed = conn.execute(
                "INSERT INTO raw.file_deliveries (supplier, file_name, fingerprint, run_id, status, row_count)"
                " VALUES (%s, %s, %s, %s, 'loaded', 0)"
                " ON CONFLICT (supplier, fingerprint) WHERE status = 'loaded' DO NOTHING"
                " RETURNING delivery_id",
                delivery,
            ).fetchone()
            if claimed:
                delivery_id = claimed[0]
                count = copy_rows(conn, supplier, path, delivery_id)
                conn.execute("UPDATE raw.file_deliveries SET row_count = %s WHERE delivery_id = %s",
                             (count, delivery_id))
                if fingerprint(path) != contents:
                    raise RuntimeError(f"{path.name} changed while it was being loaded; try again")
    except RejectedFile as error:
        return record("rejected", str(error))
    except psycopg.DataError as error:  # such as a character PostgreSQL cannot store
        return record("rejected", f"the database refused a value: {str(error).splitlines()[0]}")

    if claimed:
        return Delivery(delivery_id, path.name, "loaded", row_count=count)
    first_id, first_name = conn.execute(
        "SELECT delivery_id, file_name FROM raw.file_deliveries"
        " WHERE supplier = %s AND fingerprint = %s AND status = 'loaded'",
        (supplier_name, contents),
    ).fetchone()
    return record("skipped", f"same contents as delivery {first_id} ({first_name})")


def settle(paths: list[Path], quiet_seconds: float, timeout_seconds: float) -> None:
    """Wait until no file has changed for quiet_seconds, so none is still arriving."""
    deadline = time.monotonic() + timeout_seconds
    before = [fingerprint(path) for path in paths]
    while True:
        time.sleep(quiet_seconds)
        after = [fingerprint(path) for path in paths]
        if after == before:
            return
        if time.monotonic() > deadline:
            changing = [p.name for p, old, new in zip(paths, before, after, strict=True) if old != new]
            raise TimeoutError(f"still arriving after {timeout_seconds:.0f} seconds: {', '.join(changing)}")
        before = after


def load_new_files(conn: psycopg.Connection, supplier_name: str, folder: Path,
                   run_id: str | None = None, quiet_seconds: float = 10,
                   timeout_seconds: float = 300) -> list[Delivery]:
    """Load every file from this supplier that has not been dealt with, oldest first.

    A file that is still in the folder after being loaded or skipped is passed
    over without a new ledger entry. A rejected file is tried again every time.
    """
    done = set(conn.execute(
        "SELECT file_name, fingerprint FROM raw.file_deliveries"
        " WHERE supplier = %s AND status IN ('loaded', 'skipped')", (supplier_name,)))
    new = [path for path in folder.glob(SUPPLIERS[supplier_name].file_pattern)
           if (path.name, fingerprint(path)) not in done]
    if not new:
        return []
    settle(new, quiet_seconds, timeout_seconds)
    new.sort(key=lambda path: (path.stat().st_mtime, path.name))
    return [load_file(conn, supplier_name, path, run_id) for path in new]


def main() -> int:
    parser = argparse.ArgumentParser(description="Load one supplier file into its raw table.")
    parser.add_argument("supplier", choices=SUPPLIERS)
    parser.add_argument("path", type=Path)
    parser.add_argument("--run-id", default=os.getenv("AIRFLOW_CTX_DAG_RUN_ID"))
    args = parser.parse_args()

    with connect() as conn:
        result = load_file(conn, args.supplier, args.path, args.run_id)
    detail = result.reason or f"{result.row_count:,} rows"
    print(f"{args.path.name}: {result.status} as delivery {result.delivery_id} ({detail})")
    return 1 if result.status == "rejected" else 0


if __name__ == "__main__":
    sys.exit(main())
