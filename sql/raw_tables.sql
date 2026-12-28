-- Raw layer: exactly what each consolidator sent, one row per file row.
--
-- Every supplier column is text, so PostgreSQL can neither reject nor
-- reinterpret a value. Cleaning happens later, in dbt.
-- The columns starting with an underscore are ours, not the supplier's.
--
-- (_file_name, _line_number) identifies a row: identical rows in one file stay
-- separate, and loading the same file again cannot add them a second time.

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
    _file_name       text        NOT NULL,
    _line_number     integer     NOT NULL,  -- line in the file; the header is line 1
    _loaded_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (_file_name, _line_number)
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
    _file_name       text        NOT NULL,
    _line_number     integer     NOT NULL,  -- line in the file; the header is line 1
    _loaded_at       timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (_file_name, _line_number)
);
