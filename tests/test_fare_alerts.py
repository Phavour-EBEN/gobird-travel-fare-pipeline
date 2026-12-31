"""Tests for the alerts, covering the cases in ADR-019 and ADR-020.

They use a separate database and made-up results, and send no email. Run them
together with the loader's tests, using the command in test_fare_loader.py.
"""

import json
import os
import sys
import tempfile
import unittest
from datetime import UTC, datetime, timedelta
from pathlib import Path

import psycopg

HOME = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HOME / "plugins"))

from fare_alerts import find_problems, report  # noqa: E402
from fare_loader import connect  # noqa: E402

TEST_DB = "gobird_alerts_test"
STARTED = datetime(2026, 9, 5, 6, 0, tzinfo=UTC)
ALL_GOOD = {"load_consolidator_a": "success", "load_consolidator_b": "success", "check_freshness": "success",
            "clean_and_match": "success", "rehearse_figures": "success", "publish_figures": "success"}
NAMES_TEST = "test.gobird.every_name_is_known"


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
        conn.execute("CREATE SCHEMA raw")
        for name in ("raw_tables.sql", "alerts_table.sql"):
            conn.execute((HOME / "sql" / name).read_text(encoding="utf-8"))


def tearDownModule():
    with connect() as conn:
        conn.execute(f"DROP DATABASE {TEST_DB} WITH (FORCE)")


class AlertTestCase(unittest.TestCase):
    def setUp(self):
        self.conn = test_database()
        self.addCleanup(self.conn.close)
        self.conn.execute("TRUNCATE raw.file_deliveries, raw.fares_consolidator_a, raw.fares_consolidator_b")
        self.conn.execute("TRUNCATE ops.problems")
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.target = Path(folder.name) / "target"
        self.data = Path(folder.name) / "data"
        self.target.mkdir()
        self.data.mkdir()
        self.runs = 0

    def reject(self, contents="abc", name="fares_consolidator_b.csv", reason="line 7 has 3 values, expected 15"):
        """Record a rejected file for the next run."""
        self.conn.execute(
            "INSERT INTO raw.file_deliveries (supplier, file_name, fingerprint, status, reason, run_id)"
            " VALUES ('consolidator_b', %s, %s, 'rejected', %s, %s)",
            (name, contents, reason, f"run_{self.runs + 1}"))

    def dbt_result(self, status, rows=1, task_id="clean_and_match", age=timedelta(0)):
        """Write what dbt leaves behind when the unknown names test gives this status."""
        folder = self.target / task_id
        folder.mkdir(exist_ok=True)
        query = f"select 'city' as kind, 'Dhakka ' || n as written from generate_series(1, {rows}) as n -- end"
        (folder / "run_results.json").write_text(json.dumps({
            "metadata": {"generated_at": (STARTED + timedelta(minutes=1) - age).isoformat()},
            "results": [{"unique_id": NAMES_TEST, "status": status, "failures": rows,
                         "message": f"Got {rows} results", "compiled_code": query}]}))
        (folder / "manifest.json").write_text(json.dumps({"nodes": {NAMES_TEST: {
            "name": "every_name_is_known", "resource_type": "test",
            "original_file_path": "tests/every_name_is_known.sql",
            "raw_code": "-- Warns about each city that is not\n-- in our lists.\n\nselect 1"}}}))

    def freshness(self, status, hours):
        folder = self.target / "check_freshness"
        folder.mkdir(exist_ok=True)
        (folder / "sources.json").write_text(json.dumps({
            "metadata": {"generated_at": (STARTED + timedelta(minutes=1)).isoformat()},
            "results": [{"unique_id": "source.gobird.raw.fares_consolidator_b", "status": status,
                         "max_loaded_at": "2026-09-04T01:00:00+00:00",
                         "max_loaded_at_time_ago_in_s": hours * 3600}]}))

    def run_alerts(self, send=None, **states):
        """Run the alerts for one hourly run and return the emails sent, as (subject, body)."""
        self.runs += 1
        run_id, sent = f"run_{self.runs}", []
        problems, checked = find_problems(self.conn, run_id, STARTED, ALL_GOOD | states, self.target, self.data)
        report(self.conn, problems, checked, run_id, "http://localhost:8080/run",
               send or (lambda subject, body: sent.append((subject, body))))
        return sent


class RejectedFiles(AlertTestCase):
    def test_a_good_run_sends_nothing(self):
        self.assertEqual(self.run_alerts(), [])

    def test_a_rejected_file_is_emailed_once_while_it_stays_in_the_folder(self):
        emails = []
        for _ in range(24):
            self.reject()
            emails += self.run_alerts(load_consolidator_b="failed")
        self.assertEqual([subject for subject, _ in emails], ["[GoBird] File rejected: fares_consolidator_b.csv"])
        for part in ("line 7 has 3 values", "consolidator_b", "Look at this first", "run_1"):
            self.assertIn(part, emails[0][1])

    def test_another_broken_version_of_the_file_is_a_new_problem(self):
        self.reject("abc")
        self.assertEqual(len(self.run_alerts(load_consolidator_b="failed")), 1)
        self.reject("def")
        self.assertEqual(len(self.run_alerts(load_consolidator_b="failed")), 1)

    def test_two_rejected_files_get_two_emails(self):
        self.reject("abc", "fares_consolidator_b_1.csv")
        self.reject("def", "fares_consolidator_b_2.csv")
        self.assertEqual(len(self.run_alerts(load_consolidator_b="failed")), 2)

    def test_text_from_a_file_cannot_change_the_email(self):
        self.reject(reason="<script>alert(1)</script>")
        (_, body), = self.run_alerts(load_consolidator_b="failed")
        self.assertNotIn("<script>", body)


class DbtResults(AlertTestCase):
    def test_a_warning_explains_itself_and_names_what_it_found(self):
        self.dbt_result("warn", rows=2)
        (subject, body), = self.run_alerts()
        self.assertEqual(subject, "[GoBird] Warning: every_name_is_known")
        for part in ("each city that is not in our lists", "Dhakka 1", "Dhakka 2", "does not stop the figures"):
            self.assertIn(part, body)

    def test_a_warning_is_repeated_only_when_it_grows(self):
        sent = []
        for rows in (2, 2, 3, 3, 1, 2):
            self.dbt_result("warn", rows=rows)
            sent.append(len(self.run_alerts()))
        self.assertEqual(sent, [1, 0, 1, 0, 0, 1])

    def test_a_failed_test_says_the_figures_were_not_updated(self):
        self.dbt_result("fail")
        (subject, body), = self.run_alerts(
            clean_and_match="failed", rehearse_figures="upstream_failed", publish_figures="upstream_failed")
        self.assertEqual(subject, "[GoBird] Test failed: every_name_is_known")
        self.assertIn("figures were not updated", body)

    def test_a_problem_that_comes_back_is_emailed_again(self):
        sent = []
        for status in ("warn", "pass", "warn"):
            self.dbt_result(status)
            sent.append(len(self.run_alerts()))
        self.assertEqual(sent, [1, 0, 1])

    def test_a_stage_that_did_not_run_does_not_close_its_problems(self):
        self.dbt_result("warn", task_id="rehearse_figures")
        self.assertEqual(len(self.run_alerts()), 1)
        self.assertEqual(self.run_alerts(rehearse_figures="upstream_failed", publish_figures="upstream_failed"), [])
        self.assertEqual(self.run_alerts(), [])

    def test_a_skipped_check_does_not_close_its_problem(self):
        self.dbt_result("warn")
        self.assertEqual(len(self.run_alerts()), 1)
        self.dbt_result("skipped")
        self.run_alerts()
        self.dbt_result("warn")
        self.assertEqual(self.run_alerts(), [])

    def test_a_stage_that_crashes_is_not_judged_by_old_results(self):
        self.dbt_result("pass", age=timedelta(hours=1))
        (subject, body), = self.run_alerts(clean_and_match="failed")
        self.assertEqual(subject, "[GoBird] Task failed: clean_and_match")
        self.assertIn("Logs", body)


class SuspiciousFiles(AlertTestCase):
    def loaded(self, *sizes, supplier="consolidator_a", days_ago=0):
        """Record loaded files of these sizes, oldest first."""
        for rows in sizes:
            self.conn.execute(
                "INSERT INTO raw.file_deliveries (supplier, file_name, fingerprint, status, row_count, received_at)"
                " VALUES (%s, 'fares_consolidator_a.csv', gen_random_uuid()::text, 'loaded', %s,"
                " now() - %s * interval '1 day')", (supplier, rows, days_ago))

    def arrives(self, name, minutes_ago=60):
        path = self.data / name
        path.write_text("anything")
        changed = datetime.now(UTC).timestamp() - minutes_ago * 60
        os.utime(path, (changed, changed))
        return path

    def test_a_small_file_is_emailed_once(self):
        self.loaded(60000, 20000)
        (subject, body), = self.run_alerts()
        self.assertEqual(subject, "[GoBird] Small file: fares_consolidator_a.csv")
        self.assertIn("20,000 rows", body)
        self.assertIn("about 60,000", body)
        self.assertEqual(self.run_alerts(), [])

    def test_only_less_than_half_is_small(self):
        self.loaded(60000, 30000)
        self.assertEqual(self.run_alerts(), [])
        self.loaded(100)
        self.assertEqual(len(self.run_alerts()), 1)

    def test_the_first_file_and_the_other_supplier_are_not_compared(self):
        self.loaded(60000)
        self.loaded(2000, supplier="consolidator_b")
        self.assertEqual(self.run_alerts(), [])

    def test_one_odd_file_does_not_change_the_usual_size(self):
        self.loaded(1000, 1000, 10000, 1000, days_ago=1)
        self.assertEqual(self.run_alerts(), [])

    def test_the_usual_size_follows_a_change_to_hourly_files(self):
        self.loaded(*[60000] * 7, *[2500] * 10)
        self.assertEqual(len(self.run_alerts()), 4)  # then 2,500 is the usual size

    def test_a_small_file_is_still_reported_after_a_failed_email(self):
        def broken(subject, body):
            raise OSError("the mail server is down")

        self.loaded(60000, 20000)
        with self.assertRaises(OSError):
            self.run_alerts(send=broken)
        self.assertEqual(len(self.run_alerts()), 1)

    def test_an_old_small_file_is_closed_without_an_email(self):
        self.loaded(60000, 20000, days_ago=8)
        self.assertEqual(self.run_alerts(), [])

    def test_a_file_with_an_unexpected_name_is_emailed_until_it_is_moved(self):
        path = self.arrives("consolidator_b_fares.csv")
        (subject, body), = self.run_alerts()
        self.assertEqual(subject, "[GoBird] File not recognised: consolidator_b_fares.csv")
        self.assertIn("fares_consolidator_a or fares_consolidator_b", body)
        self.assertEqual(self.run_alerts(), [])
        path.unlink()
        self.assertEqual(self.run_alerts(), [])
        self.arrives("consolidator_b_fares.csv")
        self.assertEqual(len(self.run_alerts()), 1)

    def test_several_unexpected_names_share_an_email(self):
        for name in ("one.csv", "fares_consolidator_a.CSV", "fares_consolidator_b.csv.zip"):
            self.arrives(name)
        (subject, _), = self.run_alerts()
        self.assertIn("(and 2 more)", subject)

    def test_expected_hidden_and_arriving_files_are_left_alone(self):
        self.arrives("fares_consolidator_a_2026-09-05.csv")
        self.arrives(".gitkeep")
        self.arrives("fares_consolidator_a.csv.part", minutes_ago=1)
        self.assertEqual(self.run_alerts(), [])


class OtherProblems(AlertTestCase):
    def test_a_supplier_that_goes_quiet_is_emailed_once_per_level(self):
        sent = []
        for status, hours in (("pass", 5), ("warn", 27), ("warn", 28), ("error", 51), ("error", 52), ("pass", 1)):
            self.freshness(status, hours)
            sent.append(self.run_alerts(check_freshness="failed" if status == "error" else "success"))
        self.assertEqual([len(emails) for emails in sent], [0, 1, 0, 1, 0, 0])
        self.assertIn("27 hours", sent[1][0][1])

    def test_a_load_that_fails_without_a_rejected_file(self):
        (subject, _), = self.run_alerts(load_consolidator_a="failed")
        self.assertEqual(subject, "[GoBird] Task failed: load_consolidator_a")

    def test_a_run_that_never_got_its_turn_sends_one_email(self):
        (subject, body), = self.run_alerts(
            wait_for_turn="failed", **dict.fromkeys(ALL_GOOD, "upstream_failed"))
        self.assertEqual(subject, "[GoBird] A run gave up waiting for its turn")
        self.assertIn("not updated", body)

    def test_an_email_that_could_not_be_sent_is_tried_again(self):
        def broken(subject, body):
            raise OSError("the mail server is down")

        self.reject()
        with self.assertRaises(OSError):
            self.run_alerts(send=broken, load_consolidator_b="failed")
        self.reject()
        self.assertEqual(len(self.run_alerts(load_consolidator_b="failed")), 1)


if __name__ == "__main__":
    unittest.main()
