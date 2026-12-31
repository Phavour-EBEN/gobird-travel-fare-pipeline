"""Tests for taking turns, covering the cases in ADR-021.

They use a separate database. Run them together with the loader's tests, using
the command in test_fare_loader.py.
"""

import os
import sys
import threading
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import psycopg

HOME = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HOME / "plugins"))

from fare_loader import connect  # noqa: E402
from run_turns import take_turn, turn_started  # noqa: E402

TEST_DB = "gobird_turns_test"


def test_database():
    return psycopg.connect(
        host=os.environ["GOBIRD_DB_HOST"], port=os.environ["GOBIRD_DB_PORT"],
        user=os.environ["GOBIRD_DB_USER"], password=os.environ["GOBIRD_DB_PASSWORD"],
        dbname=TEST_DB, autocommit=True)


def setUpModule():
    with connect() as conn:
        conn.execute(f"DROP DATABASE IF EXISTS {TEST_DB} WITH (FORCE)")
        conn.execute(f"CREATE DATABASE {TEST_DB}")
    with test_database() as conn:
        conn.execute((HOME / "sql" / "run_turns_table.sql").read_text(encoding="utf-8"))


def tearDownModule():
    with connect() as conn:
        conn.execute(f"DROP DATABASE {TEST_DB} WITH (FORCE)")


class Turns(unittest.TestCase):
    def setUp(self):
        self.conn = test_database()
        self.addCleanup(self.conn.close)
        self.conn.execute("TRUNCATE ops.run_turns")
        self.active = set()

    def arrive(self, run_id):
        self.active.add(run_id)
        return take_turn(self.conn, run_id, lambda runs: len(self.active & set(runs)))

    def test_runs_go_one_at_a_time_in_the_order_they_arrived(self):
        self.assertTrue(self.arrive("backfill"))
        self.assertFalse(self.arrive("hourly"))
        self.assertFalse(self.arrive("by hand"))
        self.active.remove("backfill")
        self.assertFalse(self.arrive("by hand"))  # hourly came first
        self.assertTrue(self.arrive("hourly"))
        self.assertFalse(self.arrive("by hand"))
        self.active.remove("hourly")
        self.assertTrue(self.arrive("by hand"))

    def test_a_run_that_has_its_turn_keeps_it_when_the_step_is_tried_again(self):
        self.assertTrue(self.arrive("first"))
        self.assertFalse(self.arrive("second"))
        self.assertTrue(self.arrive("first"))

    def test_a_finished_run_that_is_started_again_goes_to_the_back(self):
        self.arrive("first")
        self.active.remove("first")
        self.assertTrue(self.arrive("second"))
        self.assertFalse(self.arrive("first"))

    def test_a_waiting_run_has_not_started(self):
        self.arrive("first")
        self.arrive("second")
        self.assertIsNotNone(turn_started(self.conn, "first"))
        self.assertIsNone(turn_started(self.conn, "second"))
        self.assertIsNone(turn_started(self.conn, "unknown"))

    def test_only_one_of_many_runs_arriving_together_may_start(self):
        runs = [f"run {n}" for n in range(8)]
        together = threading.Barrier(len(runs))

        def arrive(run_id):
            with test_database() as conn:
                together.wait()
                return take_turn(conn, run_id, len)  # every other run is unfinished

        for _ in range(10):
            self.conn.execute("TRUNCATE ops.run_turns")
            with ThreadPoolExecutor(len(runs)) as pool:
                self.assertEqual(sum(pool.map(arrive, runs)), 1)


if __name__ == "__main__":
    unittest.main()
