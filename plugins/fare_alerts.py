"""Work out what went wrong in a pipeline run, and email each problem once (ADR-019).

A problem that is still there an hour later is not emailed again, unless it has grown.
Once it is fixed, it is closed, so it would be reported again if it came back.
"""

import json
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from fnmatch import fnmatchcase
from html import escape
from pathlib import Path

import psycopg

from fare_loader import SUPPLIERS

FRESHNESS = "check_freshness"
ALERTS = "send_alerts"
WAITING = "wait_for_turn"
SMALL_FILE = 0.5  # warn when a file has fewer rows than this share of the usual number (ADR-020)
STILL_ARRIVING = 600  # seconds; a file changed more recently than this may not have its final name yet

# What a failure in each dbt stage means for Rafiq.
EFFECT = {
    "clean_and_match": "Rafiq's figures were not updated. The last good ones are still in place.",
    "rehearse_figures": "Rafiq's figures were not updated. The last good ones are still in place.",
    "publish_figures": "Some of Rafiq's tables may be newer than others until this task succeeds.",
}


@dataclass(frozen=True)
class Problem:
    key: str  # the same problem always has the same key
    task_id: str
    title: str
    what: str
    effect: str
    first_step: str
    size: int = 1
    rows: tuple[str, ...] = ()


def read_results(path: Path, run_started: datetime) -> dict | None:
    """Read a dbt results file, unless it is missing or left over from an earlier run."""
    if not path.exists():
        return None
    results = json.loads(path.read_text(encoding="utf-8"))
    written = datetime.fromisoformat(results["metadata"]["generated_at"])
    return results if written >= run_started else None


def example_rows(conn: psycopg.Connection, query: str) -> tuple[str, ...]:
    """Show the first few rows a failed test found, such as the unknown city names."""
    try:
        with conn.transaction():
            cursor = conn.execute(f"SELECT * FROM (\n{query}\n) AS found LIMIT 5")
            names = [column.name for column in cursor.description]
            return tuple(", ".join(f"{n}: {v}" for n, v in zip(names, row, strict=True)) for row in cursor)
    except psycopg.Error:
        return ("The rows could not be read. Run the test by hand to see them.",)


def failed_task(task_id: str) -> Problem:
    if task_id == WAITING:
        return Problem(
            key=f"task|{task_id}", task_id=task_id, title="A run gave up waiting for its turn",
            what="Another run has not finished, so this one did no work.",
            effect="New files are not loaded and the figures are not updated until a run gets its turn.",
            first_step="In Airflow, open gobird_fares and look for a run that has been going for hours.",
        )
    loading = task_id.startswith("load_")
    return Problem(
        key=f"task|{task_id}", task_id=task_id, title=f"Task failed: {task_id}",
        what=f"The task {task_id} stopped with an error before it could finish its work.",
        effect=EFFECT.get(task_id, "New files from this supplier may not be loaded yet." if loading
                          else "We do not know whether a supplier has gone quiet."),
        first_step=f"In Airflow, open this run, click {task_id}, then Logs. The reason is near the end.",
    )


def rejected_files(conn: psycopg.Connection, run_id: str) -> list[Problem]:
    found = conn.execute(
        "SELECT DISTINCT supplier, file_name, fingerprint, reason FROM raw.file_deliveries"
        " WHERE run_id = %s AND status = 'rejected' ORDER BY file_name", (run_id,))
    return [Problem(
        key=f"rejected|{supplier}|{name}|{contents}", task_id=f"load_{supplier}",
        title=f"File rejected: {name}",
        what=f"{name} from {supplier} was not loaded: {reason}.",
        effect="None of its bookings are in the figures. Files from the other supplier are not affected.",
        first_step=f"Open data/{name} and look at the place named above. Ask the supplier for a corrected"
                   " file, put it in the data folder and remove this one. The next hourly run loads it.",
    ) for supplier, name, contents, reason in found]


def small_files(conn: psycopg.Connection) -> list[Problem]:
    """Find loaded files with far fewer rows than the same supplier's files before them.

    It looks back a week, not only at this run, so a warning that could not be
    sent is sent by the next run. The usual size is the middle one of up to seven
    earlier files, so a single odd file does not change it.
    """
    found = conn.execute("""
        SELECT f.delivery_id, f.supplier, f.file_name, f.row_count, usual.row_count
        FROM raw.file_deliveries AS f
        CROSS JOIN LATERAL (
            SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY earlier.row_count) AS row_count
            FROM (SELECT row_count FROM raw.file_deliveries
                  WHERE supplier = f.supplier AND status = 'loaded' AND delivery_id < f.delivery_id
                  ORDER BY delivery_id DESC LIMIT 7) AS earlier
        ) AS usual
        WHERE f.status = 'loaded' AND f.received_at > now() - interval '7 days'
          AND f.row_count < %s * usual.row_count
        ORDER BY f.delivery_id""", (SMALL_FILE,))
    return [Problem(
        key=f"small|{delivery_id}", task_id=f"load_{supplier}", title=f"Small file: {name}",
        what=f"{name} from {supplier} has {rows:,} rows. This supplier usually sends about {usual:,.0f}.",
        effect="The file was loaded and its bookings are in the figures. If the file is incomplete,"
               " the rest of its bookings are missing.",
        first_step="Ask the supplier how many rows they sent. If it was more, ask for the complete file and"
                   " put it in the data folder. Bookings that are already loaded are not counted twice.",
    ) for delivery_id, supplier, name, rows, usual in found]


def unexpected_files(folder: Path, now: datetime) -> list[Problem]:
    """Find what is in the data folder that no load task will ever pick up."""
    patterns = [supplier.file_pattern for supplier in SUPPLIERS.values()]
    starts = " or ".join(supplier.table for supplier in SUPPLIERS.values())
    return [Problem(
        key=f"unexpected|{path.name}", task_id=ALERTS, title=f"File not recognised: {path.name}",
        what=f"{path.name} is in the data folder, but its name does not match any supplier, so it was not loaded.",
        effect="If it holds bookings, they are not in the figures.",
        first_step=f"If it is a supplier's file, rename it to start with {starts} and end in .csv."
                   " The next hourly run loads it. If not, move it out of the data folder.",
    ) for path in sorted(folder.iterdir())
        if not path.name.startswith(".")
        and not (path.is_file() and any(fnmatchcase(path.name, pattern) for pattern in patterns))
        and now.timestamp() - path.stat().st_mtime > STILL_ARRIVING]


def explain(node: dict) -> str:
    """Say in plain words what a dbt test checks."""
    # Our own tests start with a comment that explains them.
    note = []
    for line in node.get("raw_code", "").splitlines():
        if not line.startswith("--"):
            break
        note.append(line.lstrip("- ").strip())
    if note:
        return " ".join(note)
    if node.get("test_metadata"):
        model = (node.get("attached_node") or "").split(".")[-1]
        return f"The check {node['test_metadata']['name']} failed for {node.get('column_name')} in {model}."
    return node.get("description") or node["name"]


def dbt_problems(conn: psycopg.Connection, task_id: str, results: dict, manifest: dict) -> list[Problem]:
    nodes = {**manifest["nodes"], **manifest.get("unit_tests", {})}
    problems = []
    for result in results["results"]:
        status = result["status"]
        if status not in ("warn", "fail", "error"):
            continue
        node = nodes[result["unique_id"]]
        is_data_test = node["resource_type"] == "test" and status != "error"
        kind = {"warn": "Warning", "fail": "Test failed", "error": "dbt error"}[status]
        what = explain(node) if status != "error" else f"dbt could not run {node['name']}: {result['message']}"
        if node["resource_type"] == "unit_test" and status == "fail" and result["message"]:
            what += f" {result['message']}"
        problems.append(Problem(
            key=f"dbt|{result['unique_id']}|{status}", task_id=task_id,
            title=f"{kind}: {node['name']}", what=what,
            effect="On its own, this does not stop the figures. The bookings behind it are flagged or left out."
                   if status == "warn" else EFFECT[task_id],
            first_step=f"Read dbt/{node['original_file_path']}"
                       + (", then look at the rows below." if is_data_test else "."),
            size=result.get("failures") or 1,
            rows=example_rows(conn, result["compiled_code"]) if is_data_test else (),
        ))
    return problems


def stale_sources(results: dict) -> list[Problem]:
    problems = []
    for result in results["results"]:
        if result["status"] == "pass":
            continue
        if "max_loaded_at" not in result:  # dbt could not read the table
            return [failed_task(FRESHNESS)]
        table = result["unique_id"].split(".")[-1]
        hours = result["max_loaded_at_time_ago_in_s"] / 3600
        last = datetime.fromisoformat(result["max_loaded_at"])
        problems.append(Problem(
            key=f"stale|{table}|{result['status']}", task_id=FRESHNESS,
            title=f"No new data: {table}",
            what=f"Nothing new has been loaded into raw.{table} for {hours:.0f} hours."
                 f" The last rows arrived on {last:%d %B %Y at %H:%M} UTC.",
            effect="The figures are still correct, but this supplier's newest bookings are missing.",
            first_step=f"Look in the data folder for a new {table} file. If there is none, ask the supplier"
                       " whether it was sent. If there is one, check its name and the load task's log.",
        ))
    return problems


def find_problems(conn: psycopg.Connection, run_id: str, run_started: datetime,
                  states: dict[str, str], target: Path, folder: Path) -> tuple[list[Problem], set[str]]:
    """Return this run's problems, and the tasks whose checks were all completed."""
    problems = rejected_files(conn, run_id)
    rejected = {problem.task_id for problem in problems}
    problems += small_files(conn) + unexpected_files(folder, datetime.now(UTC))
    checked = {ALERTS}  # the folder was looked at just now

    for task_id, state in states.items():
        if state not in ("success", "failed"):
            continue  # it did not run, so it says nothing about older problems
        found: list[Problem] = []
        complete = False
        if task_id in EFFECT:
            results = read_results(target / task_id / "run_results.json", run_started)
            if results:
                manifest = json.loads((target / task_id / "manifest.json").read_text(encoding="utf-8"))
                found = dbt_problems(conn, task_id, results, manifest)
                # A skipped check says nothing about whether its problem is fixed.
                complete = all(r["status"] != "skipped" for r in results["results"])
        elif task_id == FRESHNESS:
            results = read_results(target / task_id / "sources.json", run_started)
            if results:
                found = stale_sources(results)
                complete = True
        else:
            complete = state == "success" or task_id in rejected
        if state == "failed" and task_id not in rejected and not found:
            found, complete = [failed_task(task_id)], False
        problems += found
        if complete:
            checked.add(task_id)
    return problems, checked


def write_email(problems: list[Problem], run_id: str, run_url: str) -> tuple[str, str]:
    """Return the subject and the HTML body. Text from files is escaped, never trusted."""
    first = problems[0]
    more = f" (and {len(problems) - 1} more)" if len(problems) > 1 else ""
    parts = []
    for p in problems:
        rows = "".join(f"<li>{escape(row)}</li>" for row in p.rows)
        parts.append(
            f"<h3>{escape(p.title)}</h3>"
            f"<p><b>What broke:</b> {escape(p.what)}</p>"
            f"<p><b>Effect on the figures:</b> {escape(p.effect)}</p>"
            f"<p><b>Look at this first:</b> {escape(p.first_step)}</p>"
            + (f"<p><b>Found {p.size}, for example:</b></p><ul>{rows}</ul>" if rows else ""))
    body = "<hr>".join(parts) + (
        f'<hr><p>Task: {escape(first.task_id)}<br>Run: <a href="{escape(run_url)}">{escape(run_id)}</a></p>'
        "<p>You get one email for each problem. It is sent again only if the problem grows,"
        " or comes back after being fixed.</p>")
    return f"[GoBird] {first.title}{more}", body


def report(conn: psycopg.Connection, problems: list[Problem], checked: set[str], run_id: str,
           run_url: str, send: Callable[[str, str], None]) -> int:
    """Email the problems nobody has been told about, and close the ones that are gone."""
    known = {key: (size, task_id) for key, size, task_id in conn.execute(
        "SELECT problem_key, size, task_id FROM ops.problems WHERE resolved_at IS NULL")}
    current = {problem.key: problem for problem in problems}

    for key, (size, task_id) in known.items():
        if key not in current and task_id in checked:
            conn.execute("UPDATE ops.problems SET resolved_at = now()"
                         " WHERE problem_key = %s AND resolved_at IS NULL", (key,))
        elif key in current and current[key].size < size:  # smaller now, so growing again counts
            conn.execute("UPDATE ops.problems SET size = %s"
                         " WHERE problem_key = %s AND resolved_at IS NULL", (current[key].size, key))

    # Test results from one task share an email, and so do files with unexpected names.
    # Every other problem gets its own.
    emails: dict[str, list[Problem]] = {}
    for p in current.values():
        if p.key not in known or p.size > known[p.key][0]:
            group = p.key
            if p.key.startswith("dbt|"):
                group = f"{p.task_id}|{p.key.rsplit('|', 1)[-1]}"
            elif p.key.startswith("unexpected|"):
                group = "unexpected"
            emails.setdefault(group, []).append(p)

    for group in emails.values():
        send(*write_email(group, run_id, run_url))
        # Saved after sending: a crash in between repeats an email instead of losing it.
        for p in group:
            conn.execute(
                "INSERT INTO ops.problems (problem_key, task_id, title, size, first_run_id)"
                " VALUES (%s, %s, %s, %s, %s)"
                " ON CONFLICT (problem_key) WHERE resolved_at IS NULL"
                " DO UPDATE SET size = excluded.size, last_emailed_at = now()",
                (p.key, p.task_id, p.title, p.size, run_id))
    return len(emails)
