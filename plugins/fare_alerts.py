"""Work out what went wrong in a pipeline run, and email each problem once (ADR-019).

A problem that is still there an hour later is not emailed again, unless it has grown.
Once it is fixed, it is closed, so it would be reported again if it came back.
"""

import json
from collections.abc import Callable
from dataclasses import dataclass
from datetime import datetime
from html import escape
from pathlib import Path

import psycopg

FRESHNESS = "check_freshness"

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
            effect="This did not stop the figures. The bookings behind it are flagged or left out."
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
                  states: dict[str, str], target: Path) -> tuple[list[Problem], set[str]]:
    """Return this run's problems, and the tasks whose checks were all completed."""
    problems = rejected_files(conn, run_id)
    rejected = {problem.task_id for problem in problems}
    checked = set()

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

    # Test results from one task share an email. Every other problem gets its own.
    emails: dict[str, list[Problem]] = {}
    for p in current.values():
        if p.key not in known or p.size > known[p.key][0]:
            level = p.key.rsplit("|", 1)[-1]
            emails.setdefault(f"{p.task_id}|{level}" if p.key.startswith("dbt|") else p.key, []).append(p)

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
