-- F-02: bookings that appear in both consolidators' files under different IDs.
-- Read-only: uses temporary objects, changes nothing in raw.
-- Run from the project folder in Git Bash:
--   docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
--     < analysis/f02_bookings_in_both_files.sql

\pset footer off

-- Every valid way to read a date. 05/06/2026 gives two dates, 31/02/2026 none.
CREATE FUNCTION pg_temp.readings(s text) RETURNS date[] LANGUAGE sql IMMUTABLE AS $$
    SELECT array_agg(DISTINCT t::date)
    FROM (VALUES
        (CASE WHEN s ~ '^\d{4}-\d\d-\d\d$|^\d{8}$|^\d\d-[A-Z][a-z]{2}-\d{4}$' THEN s END),
        (regexp_replace(substring(s FROM '^\d\d[/.-]\d\d[/.-](?:\d{4}|\d\d)$'),
                        '^(\d\d).(\d\d).(?:20)?(\d\d)$', '20\3-\2-\1')),   -- day first
        (regexp_replace(substring(s FROM '^\d\d[/.-]\d\d[/.-](?:\d{4}|\d\d)$'),
                        '^(\d\d).(\d\d).(?:20)?(\d\d)$', '20\3-\1-\2'))    -- month first
    ) v(t)
    WHERE pg_input_is_valid(t, 'date')
$$;

CREATE FUNCTION pg_temp.amount(s text) RETURNS numeric LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN x ~ '^-?\d+(\.\d+)?$' THEN x::numeric END
    FROM regexp_replace(s, 'BDT|,|/-|\s', '', 'g') x
$$;

CREATE TEMP TABLE city (spelling text PRIMARY KEY, code text NOT NULL);
INSERT INTO city VALUES
    ('dhaka','DAC'), ('dacca','DAC'), ('chittagong','CGP'), ('chattogram','CGP'),
    ('sylhet','ZYL'), ('coxsbazar','CXB'), ('coxbazar','CXB'), ('dubai','DXB'),
    ('doha','DOH'), ('riyadh','RUH'), ('riyad','RUH'), ('jeddah','JED'),
    ('jedda','JED'), ('abudhabi','AUH'), ('singapore','SIN'), ('colombo','CMB'),
    ('bangkok','BKK'), ('kathmandu','KTM'), ('kualalumpur','KUL'), ('kl','KUL'),
    ('delhi','DEL'), ('newdelhi','DEL'), ('chennai','MAA'), ('madras','MAA'),
    ('kolkata','CCU'), ('calcutta','CCU');

-- Both files in one shape, one row per booking ID (the F-01 rule).
CREATE TEMP TABLE bookings AS
WITH versions AS (
    SELECT 'A' AS supplier, a.booking_id AS id, a._line_number AS line,
           upper(trim(a.airline_code)) AS airline, o.code AS origin, d.code AS destination,
           pg_temp.readings(a.booking_date) AS booked, pg_temp.readings(a.depart_date) AS departs,
           pg_temp.readings(a.return_date) AS returns,
           CASE a.passengers WHEN 'one' THEN 1 ELSE nullif(nullif(a.passengers, ''), '0')::int END AS pax,
           nullif(a.cabin_class, '') AS cabin,
           a.base_fare::numeric AS base, a.taxes::numeric AS tax, a.surcharges::numeric AS fee,
           CASE WHEN a.currency = 'BDT' AND a.total_fare::numeric > 0 THEN a.total_fare::numeric END AS fare,
           (a.depart_date NOT IN ('', 'N/A', '00/00/0000', '31/02/2026'))::int
             + (a.cabin_class <> '')::int AS other_usable
    FROM raw.fares_consolidator_a a
    LEFT JOIN city o ON o.spelling = regexp_replace(lower(a.origin_city), '[^a-z]', '', 'g')
    LEFT JOIN city d ON d.spelling = regexp_replace(lower(a.destination_city), '[^a-z]', '', 'g')
    UNION ALL
    SELECT 'B', b.ref, b._line_number, b.carrier, b."from",
           CASE WHEN b."to" NOT IN ('', 'XXX', 'N/A') THEN b."to" END,
           pg_temp.readings(b.txn_dt), pg_temp.readings(b.out_date), pg_temp.readings(b.in_date),
           CASE b.pax WHEN 'two' THEN 2 WHEN '1 adult' THEN 1
                      ELSE nullif(nullif(b.pax, ''), '0')::int END,
           CASE b.class_of_service WHEN 'Y' THEN 'Economy' WHEN 'W' THEN 'Premium Economy'
                                   WHEN 'J' THEN 'Business' WHEN 'F' THEN 'First' END,
           -- a missing or zero base fare is worked out from the other amounts
           coalesce(nullif(pg_temp.amount(b.fare_amount), 0),
                    pg_temp.amount(b.grand_total) - pg_temp.amount(b.tax_amount) - pg_temp.amount(b.fee_amount)),
           pg_temp.amount(b.tax_amount), pg_temp.amount(b.fee_amount), pg_temp.amount(b.grand_total),
           (coalesce(pg_temp.amount(b.fare_amount), 0) > 0)::int + (b.grand_total <> '')::int
    FROM raw.fares_consolidator_b b
), ranked AS (
    SELECT *, row_number() OVER (
        PARTITION BY supplier, id
        ORDER BY (destination IS NOT NULL) DESC, other_usable + (pax IS NOT NULL)::int DESC, line DESC
    ) AS version_rank
    FROM versions
)
SELECT * FROM ranked WHERE version_rank = 1;

-- Candidate pairs share an airline, an origin, a possible booking date and a
-- possible departure date. The remaining details then show whether they match.
CREATE TEMP TABLE candidates AS
SELECT a.id AS a_id, b.id AS b_id,
       coalesce(a.destination = b.destination, true) AS destination_ok,
       (a.returns IS NULL AND b.returns IS NULL) OR coalesce(a.returns && b.returns, false) AS return_ok,
       coalesce(a.pax = b.pax, true) AS pax_ok,
       coalesce(abs(a.base - b.base) <= 2, true) AS base_ok,      -- B rounds some amounts
       b.destination IS NULL OR b.pax IS NULL OR a.pax IS NULL OR b.base IS NULL AS something_missing,
       a.cabin AS a_cabin, b.cabin AS b_cabin, a.fare AS a_fare, b.fare AS b_fare
FROM bookings a
JOIN bookings b ON a.supplier = 'A' AND b.supplier = 'B'
    AND a.airline = b.airline AND a.origin = b.origin
    AND a.booked && b.booked AND a.departs && b.departs;

CREATE TEMP TABLE pairs AS
SELECT * FROM candidates WHERE destination_ok AND return_ok AND pax_ok AND base_ok;

\echo '1. Pairs, and whether each booking is in only one pair'
SELECT count(*) AS pairs, count(DISTINCT a_id) AS a_bookings, count(DISTINCT b_id) AS b_bookings,
       count(*) FILTER (WHERE something_missing) AS with_a_missing_value,
       count(*) FILTER (WHERE a_cabin <> b_cabin) AS cabin_contradicts,
       count(*) FILTER (WHERE b_cabin IS NULL) AS b_cabin_blank,
       (SELECT count(*) FROM candidates
        WHERE destination_ok AND return_ok AND pax_ok AND NOT base_ok) AS all_match_except_base
FROM pairs;

\echo '2. Where the pairs sit in B: one unbroken block of IDs?'
SELECT min(b_id) AS first_id, max(b_id) AS last_id,
       max(substr(b_id, 4)::int) - min(substr(b_id, 4)::int) + 1 AS ids_in_block, count(*) AS pairs,
       (SELECT max(id) FROM bookings WHERE supplier = 'B') AS last_id_in_file
FROM pairs;

\echo '3. How far the two totals disagree'
SELECT count(*) AS pairs_with_both_totals, count(*) FILTER (WHERE abs(a_fare - b_fare) <= 2) AS totals_agree,
       round(avg(a_fare), 2) AS a_average, round(avg(b_fare), 2) AS b_average,
       round((100 * (percentile_cont(0.5) WITHIN GROUP (ORDER BY b_fare / a_fare) - 1))::numeric, 1) AS b_median_pct,
       round(100 * (min(b_fare / a_fare) - 1), 1) AS b_lowest_pct,
       round(100 * (max(b_fare / a_fare) - 1), 1) AS b_highest_pct
FROM pairs WHERE a_fare IS NOT NULL AND b_fare IS NOT NULL;

-- Combined figures. in_b_pair marks the B half of each pair, which the working
-- rule leaves out of combined figures. A's IDs rise with booking date, so the
-- shared period starts after A's last ID known to be booked before 24 August.
CREATE TEMP TABLE combined AS
SELECT k.*, p.b_id IS NOT NULL AS in_b_pair,
       k.supplier = 'B' OR k.id > (
           SELECT max(id) FROM bookings
           WHERE supplier = 'A' AND cardinality(booked) = 1 AND booked[1] < DATE '2026-08-24'
       ) AS shared_period
FROM bookings k LEFT JOIN pairs p ON k.supplier = 'B' AND p.b_id = k.id;

\echo '4. Combined bookings and average fare, pair counted twice against once'
SELECT s.period, count(*) AS counted_twice, count(*) FILTER (WHERE NOT in_b_pair) AS counted_once,
       round(100.0 * count(*) / count(*) FILTER (WHERE NOT in_b_pair) - 100, 2) AS bookings_error_pct,
       round(avg(fare), 2) AS avg_twice, round(avg(fare) FILTER (WHERE NOT in_b_pair), 2) AS avg_once,
       round(100 * (avg(fare) / avg(fare) FILTER (WHERE NOT in_b_pair) - 1), 2) AS avg_error_pct
FROM combined CROSS JOIN LATERAL (VALUES ('whole files', true), ('shared 13 days', shared_period)) s(period, included)
WHERE s.included GROUP BY 1 ORDER BY 1 DESC;

\echo '5. Airlines whose combined average moves most'
SELECT * FROM (
    SELECT s.period, airline, round(avg(fare)) AS avg_twice,
           round(avg(fare) FILTER (WHERE NOT in_b_pair)) AS avg_once,
           round(100 * (avg(fare) / avg(fare) FILTER (WHERE NOT in_b_pair) - 1), 2) AS error_pct,
           row_number() OVER (PARTITION BY s.period
               ORDER BY abs(avg(fare) / avg(fare) FILTER (WHERE NOT in_b_pair) - 1) DESC) AS n
    FROM combined CROSS JOIN LATERAL (VALUES ('whole files', true), ('shared 13 days', shared_period)) s(period, included)
    WHERE s.included GROUP BY 1, 2
) x WHERE n <= 3 ORDER BY period DESC, n;

\echo '6. Busiest routes in the shared 13 days'
SELECT origin || '-' || destination AS route, count(*) AS counted_twice,
       count(*) FILTER (WHERE NOT in_b_pair) AS counted_once,
       rank() OVER (ORDER BY count(*) DESC) AS rank_twice,
       rank() OVER (ORDER BY count(*) FILTER (WHERE NOT in_b_pair) DESC) AS rank_once
FROM combined WHERE shared_period AND destination IS NOT NULL
GROUP BY 1 ORDER BY counted_once DESC, route LIMIT 6;

\echo '7. Dhaka to Riyadh, whole files'
SELECT count(*) AS counted_twice, count(*) FILTER (WHERE NOT in_b_pair) AS counted_once
FROM combined WHERE origin = 'DAC' AND destination = 'RUH';
