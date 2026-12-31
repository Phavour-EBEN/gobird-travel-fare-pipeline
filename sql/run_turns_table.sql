-- Which pipeline run may work next, so that two never change the data at the
-- same time (ADR-021). Finished runs are removed when the next one starts.
--
-- Run from the project folder in Git Bash:
--   docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < sql/run_turns_table.sql

CREATE SCHEMA IF NOT EXISTS ops;

CREATE TABLE IF NOT EXISTS ops.run_turns (
    turn       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,  -- lower goes first
    run_id     text        NOT NULL UNIQUE,
    arrived_at timestamptz NOT NULL DEFAULT now(),
    started_at timestamptz                                       -- empty while it waits
);
