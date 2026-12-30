-- What the pipeline has already sent an email about, so that a problem which is
-- still there an hour later is not reported again (ADR-019).
--
-- Run from the project folder in Git Bash:
--   docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < sql/alerts_table.sql

CREATE SCHEMA IF NOT EXISTS ops;

CREATE TABLE IF NOT EXISTS ops.problems (
    problem_id      bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    problem_key     text        NOT NULL,  -- the same problem always has the same key
    task_id         text        NOT NULL,  -- the Airflow task that found it
    title           text        NOT NULL,
    size            integer     NOT NULL,  -- such as how many names are unknown
    first_run_id    text        NOT NULL,
    first_seen_at   timestamptz NOT NULL DEFAULT now(),
    last_emailed_at timestamptz NOT NULL DEFAULT now(),
    resolved_at     timestamptz            -- empty while the problem is still there
);

-- A problem can come back after it was fixed, but it is open only once at a time.
CREATE UNIQUE INDEX IF NOT EXISTS problems_open_once
    ON ops.problems (problem_key) WHERE resolved_at IS NULL;
