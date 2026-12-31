"""Let only one pipeline run work at a time (ADR-021).

Airflow limits normal runs and backfill runs separately, so its own limit does not
stop one of each from changing the same tables together. Each run takes a numbered
turn here, and waits until every run with a lower number has finished.
"""

from collections.abc import Callable
from datetime import datetime

import psycopg


def take_turn(conn: psycopg.Connection, run_id: str, count_active: Callable[[list[str]], int]) -> bool:
    """Return True when this run may start. count_active says how many of the given runs are unfinished."""
    with conn.transaction():
        # One at a time, so that no run misses another that is taking its number right now.
        conn.execute("LOCK TABLE ops.run_turns IN SHARE ROW EXCLUSIVE MODE")
        conn.execute("INSERT INTO ops.run_turns (run_id) VALUES (%s) ON CONFLICT (run_id) DO NOTHING", (run_id,))
        turn = conn.execute("SELECT turn FROM ops.run_turns WHERE run_id = %s", (run_id,)).fetchone()[0]
    earlier = [row[0] for row in conn.execute(
        "SELECT run_id FROM ops.run_turns WHERE turn < %s ORDER BY turn", (turn,))]
    if earlier and count_active(earlier):
        print(f"Waiting for: {', '.join(earlier)}")
        return False
    # Removing finished runs also means that one which is started again gets a new number.
    conn.execute("DELETE FROM ops.run_turns WHERE turn < %s", (turn,))
    conn.execute("UPDATE ops.run_turns SET started_at = now() WHERE run_id = %s", (run_id,))
    return True


def turn_started(conn: psycopg.Connection, run_id: str) -> datetime | None:
    """When this run's turn began, or None if it never did."""
    row = conn.execute("SELECT started_at FROM ops.run_turns WHERE run_id = %s", (run_id,)).fetchone()
    return row[0] if row else None
