"""Tests for the loader, covering the cases in ADR-012, ADR-013 and ADR-014.

They create a separate database, use made-up rows, and drop it at the end, so
the real raw tables are never touched. Run from the project folder in Git Bash:

    MSYS_NO_PATHCONV=1 docker compose run --rm --no-deps -T \\
        -v ./tests:/opt/airflow/tests -v ./sql:/opt/airflow/sql \\
        -v ./watchman:/opt/airflow/watchman \\
        --entrypoint python airflow-scheduler -m unittest discover -s /opt/airflow/tests -v
"""

import os
import subprocess
import sys
import tempfile
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest import mock

import psycopg

HOME = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HOME / "plugins"))

import fare_loader  # noqa: E402
from fare_loader import SUPPLIERS, connect, load_file, load_new_files  # noqa: E402
from withdraw_file import CannotWithdraw, withdraw  # noqa: E402

TEST_DB = "gobird_loader_test"
HEADER = ",".join(SUPPLIERS["consolidator_b"].columns)


def row(ref, total="100.00"):
    return f'{ref},01-01-2026,EK,DAC,DXB,02-02-2026,,Y,80.00,15.00,5.00,"{total}",BDT,1,TEST'


def test_database():
    """Always the test database, even when two tests or threads connect at once."""
    return psycopg.connect(
        host=os.environ["GOBIRD_DB_HOST"], port=os.environ["GOBIRD_DB_PORT"],
        user=os.environ["GOBIRD_DB_USER"], password=os.environ["GOBIRD_DB_PASSWORD"],
        dbname=TEST_DB, autocommit=True)


def setUpModule():
    with connect() as conn:
        conn.execute(f"DROP DATABASE IF EXISTS {TEST_DB} WITH (FORCE)")
        conn.execute(f"CREATE DATABASE {TEST_DB}")
    with test_database() as conn:
        conn.execute("CREATE SCHEMA raw")
        conn.execute((HOME / "sql" / "raw_tables.sql").read_text(encoding="utf-8"))


def tearDownModule():
    with connect() as conn:
        conn.execute(f"DROP DATABASE {TEST_DB} WITH (FORCE)")


class LoaderTestCase(unittest.TestCase):
    def setUp(self):
        self.conn = test_database()
        self.addCleanup(self.conn.close)
        self.conn.execute("TRUNCATE raw.file_deliveries, raw.fares_consolidator_a, raw.fares_consolidator_b")
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def write(self, name, *lines, header=HEADER):
        path = self.folder / name
        path.write_bytes("".join(f"{line}\r\n" for line in (header, *lines)).encode())
        return path

    def load(self, path):
        return load_file(self.conn, "consolidator_b", path)

    def rows(self):
        return self.conn.execute(
            "SELECT ref, grand_total, _line_number FROM raw.fares_consolidator_b"
            " ORDER BY _delivery_id, _line_number").fetchall()

    def statuses(self):
        return [s for (s,) in self.conn.execute(
            "SELECT status FROM raw.file_deliveries ORDER BY delivery_id")]


class LoadFileTest(LoaderTestCase):
    def test_new_file_is_loaded_unchanged(self):
        result = self.load(self.write("mon.csv", row("FA-1", "BDT 4,500.00"), row("FA-2", ""), row("FA-2", "")))
        self.assertEqual((result.status, result.row_count), ("loaded", 3))
        self.assertEqual(self.rows(), [("FA-1", "BDT 4,500.00", 2), ("FA-2", "", 3), ("FA-2", "", 4)])
        self.assertEqual(
            self.conn.execute("SELECT status, row_count FROM raw.file_deliveries").fetchall(), [("loaded", 3)])

    def test_same_contents_under_a_new_name_are_skipped(self):
        self.load(self.write("mon.csv", row("FA-1")))
        result = self.load(self.write("copy.csv", row("FA-1")))
        self.assertEqual(result.status, "skipped")
        self.assertIn("mon.csv", result.reason)
        self.assertEqual(len(self.rows()), 1)

    def test_new_contents_under_an_old_name_are_added(self):
        self.load(self.write("fares.csv", row("FA-1", "100.00")))
        result = self.load(self.write("fares.csv", row("FA-1", "125.00"), row("FA-2")))
        self.assertEqual(result.status, "loaded")
        self.assertEqual(self.rows(), [("FA-1", "100.00", 2), ("FA-1", "125.00", 2), ("FA-2", "100.00", 3)])

    def test_bad_files_are_rejected_with_a_reason(self):
        no_total = HEADER.replace("grand_total,", "")
        cases = {
            "missing columns: grand_total": self.write("a.csv", row("FA-1"), header=no_total),
            "unexpected columns: discount": self.write("b.csv", row("FA-1") + ",1", header=HEADER + ",discount"),
            "appears twice": self.write("c.csv", row("FA-1") + ",1", header=HEADER + ",ref"),
            "line 3 has 2 values, expected 15": self.write("d.csv", row("FA-1"), "FA-2,01-0"),
            "no rows": self.write("e.csv"),
            "cannot be read as CSV": self.write("f.csv", row("FA-1"), 'FA-2,"never closed'),
        }
        for name, contents, reason in (
            ("g.csv", b"", "the file is empty"),
            ("h.csv", f"{HEADER}\r\n".encode() + b"\xff\xfe\r\n", "not UTF-8"),
            ("i.csv", f"{HEADER}\r\n{row('FA-1')}\r\n{row('FA-2')}\r\n".replace("FA-2", "FA\0").encode(), "refused"),
        ):
            cases[reason] = self.folder / name
            cases[reason].write_bytes(contents)
        for reason, path in cases.items():
            with self.subTest(reason):
                result = self.load(path)
                self.assertEqual(result.status, "rejected")
                self.assertIn(reason, result.reason)
        self.assertEqual(self.rows(), [])
        self.assertEqual(self.statuses(), ["rejected"] * len(cases))

    def test_rejected_file_can_be_tried_again(self):
        path = self.write("mon.csv", row("FA-1"))
        with mock.patch.object(fare_loader, "copy_rows", side_effect=fare_loader.RejectedFile("our mistake")):
            self.assertEqual(self.load(path).status, "rejected")
        self.assertEqual(self.load(path).status, "loaded")

    def test_columns_in_another_order_are_matched_by_name(self):
        columns = HEADER.split(",")
        values = dict(zip(columns, (f"v{i}" for i in range(len(columns))), strict=True))
        backwards = columns[::-1]
        self.load(self.write("mon.csv", ",".join(values[c] for c in backwards), header=",".join(backwards)))
        self.assertEqual(self.rows(), [(values["ref"], values["grand_total"], 2)])

    def test_line_numbers_point_at_the_file(self):
        self.load(self.write("mon.csv", row("FA-1", "10\r\n0"), "", row("FA-2")))
        self.assertEqual([(ref, line) for ref, _, line in self.rows()], [("FA-1", 2), ("FA-2", 5)])

    def test_file_that_changes_while_loading_is_not_kept(self):
        path = self.write("mon.csv", row("FA-1"))
        with mock.patch.object(fare_loader, "fingerprint", side_effect=["before", "after"]):
            with self.assertRaisesRegex(RuntimeError, "changed while"):
                self.load(path)
        self.assertEqual((self.rows(), self.statuses()), ([], []))

    def test_same_file_loaded_twice_at_once(self):
        path = self.write("mon.csv", *(row(f"FA-{i}") for i in range(20_000)))

        def load(_):
            with test_database() as conn:
                return load_file(conn, "consolidator_b", path).status

        with ThreadPoolExecutor(2) as pool:
            self.assertEqual(sorted(pool.map(load, range(2))), ["loaded", "skipped"])
        self.assertEqual(len(self.rows()), 20_000)

    def test_crash_halfway_leaves_nothing_behind(self):
        path = self.write("big.csv", *(row(f"FA-{i}") for i in range(300_000)))
        process = subprocess.Popen(
            [sys.executable, fare_loader.__file__, "consolidator_b", str(path)],
            env={**os.environ, "GOBIRD_DB_NAME": TEST_DB}, stdout=subprocess.DEVNULL)
        self.addCleanup(process.kill)
        progress = ("SELECT coalesce(max(tuples_processed), 0) FROM pg_stat_progress_copy"
                    " WHERE datname = current_database()")
        deadline = time.monotonic() + 30
        while (copied := self.conn.execute(progress).fetchone()[0]) == 0:
            self.assertIsNone(process.poll(), "the load finished before it could be stopped")
            self.assertLess(time.monotonic(), deadline, "the load never started")
            time.sleep(0.01)
        process.kill()  # the same as pulling the plug
        process.wait()
        self.assertGreater(copied, 0)
        # The retry waits for the database to undo the dead load, then succeeds.
        result = self.load(path)
        self.assertEqual((result.status, result.row_count), ("loaded", 300_000))
        self.assertEqual(self.statuses(), ["loaded"])
        self.assertEqual(self.conn.execute("SELECT count(*) FROM raw.fares_consolidator_b").fetchone()[0], 300_000)


class NewFilesTest(LoaderTestCase):
    def load_new(self, quiet_seconds=0, **options):
        results = load_new_files(self.conn, "consolidator_b", self.folder, quiet_seconds=quiet_seconds, **options)
        return [(r.file_name, r.status) for r in results]

    def test_only_new_files_are_loaded_and_looking_again_adds_nothing(self):
        self.write("fares_consolidator_b.csv", row("FA-1"))
        self.write("fares_consolidator_a.csv", "another supplier's file")
        self.assertEqual(self.load_new(), [("fares_consolidator_b.csv", "loaded")])
        self.assertEqual(self.load_new(), [])
        self.write("fares_consolidator_b_0900.csv", row("FA-2"))
        self.write("fares_consolidator_b_copy.csv", row("FA-1"))
        self.assertEqual(sorted(self.load_new()), [
            ("fares_consolidator_b_0900.csv", "loaded"), ("fares_consolidator_b_copy.csv", "skipped")])
        self.assertEqual(self.load_new(), [])
        self.assertEqual(sorted(self.statuses()), ["loaded", "loaded", "skipped"])

    def test_oldest_file_is_loaded_first(self):
        for name, modified in (("fares_consolidator_b_1.csv", 2_000), ("fares_consolidator_b_2.csv", 1_000)):
            os.utime(self.write(name, row(name)), (modified, modified))
        self.assertEqual([name for name, _ in self.load_new()],
                         ["fares_consolidator_b_2.csv", "fares_consolidator_b_1.csv"])

    def test_rejected_file_does_not_stop_the_next_one(self):
        bad = self.write("fares_consolidator_b_1.csv", "FA-1,cut off")
        os.utime(bad, (1_000, 1_000))
        self.write("fares_consolidator_b_2.csv", row("FA-2"))
        self.assertEqual([status for _, status in self.load_new()], ["rejected", "loaded"])
        self.assertEqual(self.load_new(), [("fares_consolidator_b_1.csv", "rejected")])

    def test_waits_for_a_file_that_is_still_arriving(self):
        path = self.write("fares_consolidator_b.csv", "FA-1,01-0")  # cut off for now

        def rest_arrives(_):
            self.write(path.name, row("FA-1"), row("FA-2"))

        with mock.patch.object(fare_loader.time, "sleep", side_effect=rest_arrives):
            self.assertEqual(self.load_new(), [("fares_consolidator_b.csv", "loaded")])
        self.assertEqual(len(self.rows()), 2)

    def test_gives_up_on_a_file_that_never_stops_changing(self):
        path = self.write("fares_consolidator_b.csv", row("FA-0"))
        refs = iter(range(1, 1_000))
        with mock.patch.object(fare_loader.time, "sleep",
                               side_effect=lambda _: self.write(path.name, row(f"FA-{next(refs)}"))):
            with self.assertRaisesRegex(TimeoutError, "still arriving"):
                self.load_new(timeout_seconds=0)
        self.assertEqual((self.rows(), self.statuses()), ([], []))


class WithdrawTest(LoaderTestCase):
    def test_only_that_file_is_taken_out_and_it_can_come_back(self):
        wrong = self.write("fares_consolidator_b_wrong.csv", row("FA-1", "9.00"), row("FA-2", "9.00"))
        self.load(self.write("fares_consolidator_b_good.csv", row("FA-3")))
        delivery = self.load(wrong)
        contents = wrong.read_bytes()
        with self.assertRaisesRegex(CannotWithdraw, "still in"):
            withdraw(self.conn, delivery.delivery_id, "in dollars", self.folder)
        self.assertEqual((len(self.rows()), self.statuses()), (3, ["loaded", "loaded"]))

        wrong.unlink()
        self.assertEqual(withdraw(self.conn, delivery.delivery_id, "in dollars", self.folder), (wrong.name, 2))
        self.assertEqual(self.rows(), [("FA-3", "100.00", 2)])
        self.assertEqual(self.statuses(), ["loaded", "rejected"])
        with self.assertRaisesRegex(CannotWithdraw, "not a loaded file"):
            withdraw(self.conn, delivery.delivery_id, "again", self.folder)

        wrong.write_bytes(contents)
        self.assertEqual(self.load(wrong).status, "loaded")


if __name__ == "__main__":
    unittest.main()
