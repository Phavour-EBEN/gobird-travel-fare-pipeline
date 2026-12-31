"""Cut the two supplier files into pieces, to rehearse the change request.

    history/   every booking made before 3 September 2026, and those without a settled date
    late_day/  3 September, one file for each hour
    hourly/    4 and 5 September, one file for each hour
    ten_times/ consolidator A's file ten times over, with new booking IDs in the copies

Together, the first three hold every row of the original files exactly once, so
the figures must end up the same as from the originals. Run from the project
folder in Git Bash; the originals are only read:

    MSYS_NO_PATHCONV=1 docker compose exec -T airflow-scheduler python - /tmp/change_request/files < scripts/make_rehearsal_files.py
"""

import csv
import sys
from datetime import date
from pathlib import Path

sys.path.insert(0, "/opt/airflow/plugins")
from fare_loader import SUPPLIERS, connect, read_file  # noqa: E402

DATA = Path("/opt/airflow/data")
LATE_DAY = date(2026, 9, 3)


def write(path: Path, header: list[str], rows: list[list[str]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)


def main(out: Path) -> None:
    for name, supplier in SUPPLIERS.items():
        with connect() as conn:
            # Every row of the original file, with the day the pipeline settled on for its booking.
            days = dict(conn.execute(f"""
                SELECT line_number, booking_date FROM staging.stg_{supplier.table}
                JOIN intermediate.int_booking_dates USING (supplier, booking_id)
                WHERE file_name = %s""", (f"{supplier.table}.csv",)))
        lines = read_file(DATA / f"{supplier.table}.csv", supplier.columns)
        _, header = next(lines)
        history, by_day, total = [], {}, 0
        for line, row in lines:
            total += 1
            day = days.get(line)
            (by_day.setdefault(day, []) if day and day >= LATE_DAY else history).append(row)

        write(out / "history" / f"{supplier.table}_history.csv", header, history)
        written = len(history)
        for day, rows in sorted(by_day.items()):
            folder = "late_day" if day == LATE_DAY else "hourly"
            for hour in range(24):
                part = rows[len(rows) * hour // 24: len(rows) * (hour + 1) // 24]
                written += len(part)
                if part:
                    write(out / folder / f"{supplier.table}_{day}T{hour:02}.csv", header, part)
        print(f"{name}: {total:,} rows, {written:,} written;"
              f" history {len(history):,}, " + ", ".join(f"{d} {len(r):,}" for d, r in sorted(by_day.items())))
        if written != total:
            raise SystemExit("some rows were lost")

        if name == "consolidator_a":
            rows = [row for _, row in list(read_file(DATA / f"{supplier.table}.csv", supplier.columns))[1:]]
            at = header.index("booking_id")
            copies = [row if n == 0 or not row[at] else [*row[:at], f"{row[at]}-{n}", *row[at + 1:]]
                      for n in range(10) for row in rows]
            write(out / "ten_times" / f"{supplier.table}_ten_times.csv", header, copies)
            print(f"ten times: {len(copies):,} rows")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
