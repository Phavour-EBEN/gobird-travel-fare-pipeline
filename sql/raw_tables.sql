-- Raw layer: a ledger of every file that arrived, and exactly what each
-- consolidator sent, one row per file row (ADR-001, ADR-012).
--
-- Every supplier column is text, so PostgreSQL can neither reject nor
-- reinterpret a value. Cleaning happens later, in dbt.
-- The columns starting with an underscore are ours, not the supplier's.
--
-- Run from the project folder in Git Bash:
--   docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < sql/raw_tables.sql

CREATE TABLE IF NOT EXISTS raw.file_deliveries (
    delivery_id bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,  -- higher = newer
    supplier    text        NOT NULL,
    file_name   text        NOT NULL,
    fingerprint text        NOT NULL,  -- SHA-256 of the file's contents
    received_at timestamptz NOT NULL DEFAULT now(),
    row_count   integer,               -- rows loaded; empty unless status is loaded
    status      text        NOT NULL CHECK (status IN ('loaded', 'skipped', 'rejected')),
    reason      text,                  -- why it was skipped or rejected
    run_id      text,                  -- the Airflow run, when there is one
    CHECK ((status = 'loaded') = (row_count IS NOT NULL)),
    CHECK ((status = 'loaded') = (reason IS NULL))
);

-- The same contents can be loaded only once per supplier. Rejected files are
-- not covered, so they can be tried again.
CREATE UNIQUE INDEX IF NOT EXISTS file_deliveries_loaded_once
    ON raw.file_deliveries (supplier, fingerprint) WHERE status = 'loaded';

CREATE TABLE IF NOT EXISTS raw.fares_consolidator_a (
    booking_id       text,
    booking_date     text,
    airline_code     text,
    airline_name     text,
    origin_city      text,
    destination_city text,
    depart_date      text,
    return_date      text,
    cabin_class      text,
    base_fare        text,
    taxes            text,
    surcharges       text,
    total_fare       text,
    currency         text,
    passengers       text,
    channel          text,
    _delivery_id     bigint      NOT NULL REFERENCES raw.file_deliveries,
    _file_name       text        NOT NULL,
    _line_number     integer     NOT NULL,  -- line in the file; the header is line 1
    _loaded_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (_delivery_id, _line_number)
);

CREATE TABLE IF NOT EXISTS raw.fares_consolidator_b (
    ref              text,
    txn_dt           text,
    carrier          text,
    "from"           text,
    "to"             text,
    out_date         text,
    in_date          text,
    class_of_service text,
    fare_amount      text,
    tax_amount       text,
    fee_amount       text,
    grand_total      text,
    ccy              text,
    pax              text,
    source           text,
    _delivery_id     bigint      NOT NULL REFERENCES raw.file_deliveries,
    _file_name       text        NOT NULL,
    _line_number     integer     NOT NULL,  -- line in the file; the header is line 1
    _loaded_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (_delivery_id, _line_number)
);
