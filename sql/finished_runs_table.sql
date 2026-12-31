-- When each pipeline run reached its end and reported its problems. The watchman
-- raises the alarm when the newest one is too old (ADR-023).
--
-- Run from the project folder in Git Bash:
--   docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < sql/finished_runs_table.sql

CREATE SCHEMA IF NOT EXISTS ops;

CREATE TABLE IF NOT EXISTS ops.finished_runs (
    run_id            text        PRIMARY KEY,
    finished_at       timestamptz NOT NULL DEFAULT now(),
    figures_published boolean     NOT NULL  -- false when a problem stopped the figures
);
