-- F-03: dates that can be read as day-month or month-day.
-- Read-only: uses temporary objects, changes nothing in raw.
-- Run from the project folder in Git Bash:
--   docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
--     < analysis/f03_two_reading_dates.sql

\pset footer off

-- One reading of a date, or NULL if that reading is not a real date.
-- style: 'day' = day first, 'month' = month first. Dates that spell out the
-- month or start with the year read the same way under both.
CREATE FUNCTION pg_temp.read_as(s text, style text) RETURNS date LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN pg_input_is_valid(t, 'date') THEN t::date END
    FROM (SELECT CASE
        WHEN s ~ '^\d{4}-\d\d-\d\d$|^\d{8}$|^\d\d-[A-Z][a-z]{2}-\d{4}$' THEN s
        WHEN s ~ '^\d\d[/.-]\d\d[/.-](\d{4}|\d\d)$' THEN regexp_replace(
            s, '^(\d\d).(\d\d).(?:20)?(\d\d)$',
            CASE style WHEN 'day' THEN '20\3-\2-\1' ELSE '20\3-\1-\2' END)
    END) x(t)
$$;

CREATE FUNCTION pg_temp.readings(s text) RETURNS date[] LANGUAGE sql IMMUTABLE AS $$
    SELECT coalesce(array_agg(DISTINCT d) FILTER (WHERE d IS NOT NULL), '{}')
    FROM (VALUES (pg_temp.read_as(s, 'day')), (pg_temp.read_as(s, 'month'))) v(d)
$$;

-- One row per booking ID (the F-01 rule).
CREATE TEMP TABLE kept AS
WITH versions AS (
    SELECT 'A' AS supplier, booking_id AS id, _line_number AS line, true AS destination_known,
           booking_date AS booked_text, depart_date AS depart_text, return_date AS return_text,
           CASE WHEN currency = 'BDT' AND total_fare::numeric > 0 THEN total_fare::numeric END AS fare,
           (depart_date NOT IN ('', 'N/A', '00/00/0000', '31/02/2026'))::int
             + (cabin_class <> '')::int + (passengers NOT IN ('', '0'))::int AS usable
    FROM raw.fares_consolidator_a
    UNION ALL
    SELECT 'B', ref, _line_number, "to" NOT IN ('', 'XXX', 'N/A'), txn_dt, out_date, in_date,
           NULL,   -- fares are only compared for A, which covers the peak seasons
           (coalesce(nullif(regexp_replace(fare_amount, '[^0-9.]', '', 'g'), ''), '0')::numeric > 0)::int
             + (grand_total <> '')::int + (pax NOT IN ('', '0'))::int
    FROM raw.fares_consolidator_b
)
SELECT DISTINCT ON (supplier, id) *
FROM versions ORDER BY supplier, id, destination_known DESC, usable DESC, line DESC;

-- Booking dates. A's IDs rise with booking date, so a two-reading date must sit
-- between its nearest clear neighbours. B's file covers 24 Aug to 5 Sep 2026.
-- A's first ID has no earlier neighbour, so its clear travel date settles it.
-- Each distinct text is parsed once, because the same dates repeat many times.
CREATE TEMP TABLE date_text AS
SELECT t, pg_temp.readings(t) AS dates
FROM (SELECT booked_text AS t FROM kept UNION SELECT depart_text FROM kept
      UNION SELECT return_text FROM kept) x;

CREATE TEMP TABLE parsed AS
SELECT k.*, b.dates AS r, d.dates AS c, q.dates AS ret
FROM kept k
JOIN date_text b ON b.t = k.booked_text
JOIN date_text d ON d.t = k.depart_text
JOIN date_text q ON q.t = k.return_text;

CREATE TEMP TABLE booked AS
WITH known AS (
    SELECT *, CASE WHEN cardinality(r) = 1 THEN r[1] END AS clear FROM parsed
), bounds AS (
    SELECT *,
           CASE supplier WHEN 'B' THEN DATE '2026-08-24' ELSE max(clear) OVER (
               PARTITION BY supplier ORDER BY id) END AS earliest,
           CASE supplier WHEN 'B' THEN DATE '2026-09-05' ELSE min(clear) OVER (
               PARTITION BY supplier ORDER BY id DESC) END AS latest
    FROM known
)
SELECT b.*, f.fits, CASE WHEN cardinality(f.fits) = 1 THEN f.fits[1] END AS booked
FROM bounds b CROSS JOIN LATERAL (
    SELECT array_agg(d) AS fits FROM unnest(b.r) d
    WHERE d BETWEEN coalesce(b.earliest, d) AND coalesce(b.latest, d)
      AND (b.earliest IS NOT NULL OR cardinality(b.c) <> 1 OR b.c[1] - d BETWEEN 1 AND 120)
) f;

-- The possible travel dates that survive each clue:
--   in_window: 1 to 120 days after booking; stay_ok: also 3 to 30 days before return.
CREATE FUNCTION pg_temp.in_window(c date[], booked date) RETURNS date[] LANGUAGE sql IMMUTABLE AS $$
    SELECT coalesce(array_agg(d), '{}') FROM unnest(c) d WHERE d - booked BETWEEN 1 AND 120
$$;
CREATE FUNCTION pg_temp.stay_ok(c date[], returns date[]) RETURNS date[] LANGUAGE sql IMMUTABLE AS $$
    SELECT coalesce(array_agg(d), '{}') FROM unnest(c) d
    WHERE EXISTS (SELECT FROM unnest(returns) r WHERE r - d BETWEEN 3 AND 30)
$$;

-- The clues are only needed where two readings remain.
CREATE TEMP TABLE windowed AS
SELECT *, CASE WHEN cardinality(c) = 2 THEN pg_temp.in_window(c, booked) END AS w FROM booked;

CREATE TEMP TABLE travel AS
SELECT x.*,
       CASE WHEN cardinality(c) = 0 THEN '6 unreadable'
            WHEN cardinality(c) = 1 THEN '1 one reading only'
            WHEN day_first_separator THEN '2 separator is always day first'
            WHEN cardinality(w) = 1 THEN '3 booking to travel, 1-120 days'
            WHEN cardinality(s) = 1 THEN '4 length of stay, 3-30 days'
            ELSE '5 still two readings' END AS settled_by,
       CASE WHEN cardinality(c) = 1 THEN c[1]
            WHEN day_first_separator THEN pg_temp.read_as(depart_text, 'day')
            WHEN cardinality(w) = 1 THEN w[1]
            WHEN cardinality(s) = 1 THEN s[1] END AS travel_date,
       coalesce(pg_temp.read_as(depart_text, 'day'), pg_temp.read_as(depart_text, 'month')) AS if_day_first,
       coalesce(pg_temp.read_as(depart_text, 'month'), pg_temp.read_as(depart_text, 'day')) AS if_month_first
FROM (
    SELECT b.*, CASE WHEN cardinality(w) = 2 THEN pg_temp.stay_ok(w, ret) END AS s,
           substr(depart_text, 3, 1) = CASE supplier WHEN 'A' THEN '.' ELSE '/' END AS day_first_separator
    FROM windowed b
) x;

\echo '1. Which styles each separator uses (every date column, one-reading dates only)'
SELECT supplier, substr(t, 3, 1) AS separator,
       count(*) FILTER (WHERE pg_temp.read_as(t, 'month') IS NULL) AS must_be_day_first,
       count(*) FILTER (WHERE pg_temp.read_as(t, 'day') IS NULL) AS must_be_month_first
FROM kept CROSS JOIN LATERAL (VALUES (booked_text), (depart_text), (return_text)) v(t)
WHERE t ~ '^\d\d[/.-]\d\d[/.-](\d{4}|\d\d)$' AND cardinality(pg_temp.readings(t)) = 1
  AND (pg_temp.read_as(t, 'day') IS NULL OR pg_temp.read_as(t, 'month') IS NULL)
GROUP BY 1, 2 ORDER BY 1, 2;

\echo '2. Booking dates'
SELECT supplier, count(*) AS bookings, count(*) FILTER (WHERE cardinality(r) = 2) AS two_readings,
       count(*) FILTER (WHERE booked IS NULL) AS not_settled
FROM travel GROUP BY 1 ORDER BY 1;

\echo '3. Travel dates: which clue settled each one'
SELECT settled_by, count(*) FILTER (WHERE supplier = 'A') AS a, count(*) FILTER (WHERE supplier = 'B') AS b
FROM travel GROUP BY 1 ORDER BY 1;

\echo '4. Do dates with one reading obey the two limits?'
SELECT supplier, count(*) AS clear_travel_dates,
       count(*) FILTER (WHERE c[1] - booked NOT BETWEEN 1 AND 120) AS outside_1_to_120_days,
       count(*) FILTER (WHERE cardinality(ret) = 1 AND ret[1] - c[1] NOT BETWEEN 3 AND 30) AS stay_outside_3_to_30,
       count(*) FILTER (WHERE cardinality(ret) = 1 AND ret[1] < c[1]) AS return_before_departure
FROM travel WHERE cardinality(c) = 1 GROUP BY 1 ORDER BY 1;

\echo '5. Test: add the swapped twin to dates written unambiguously, let clues 3 and 4 choose'
SELECT supplier, count(*) AS tested,
       count(*) FILTER (WHERE answer = c[1]) AS chose_right,
       count(*) FILTER (WHERE answer <> c[1]) AS chose_wrong,
       count(*) FILTER (WHERE answer IS NULL) AS undecided
FROM (
    SELECT supplier, c, CASE WHEN cardinality(w2) = 1 THEN w2[1]
                             WHEN cardinality(s2) = 1 THEN s2[1] END AS answer
    FROM travel
    CROSS JOIN LATERAL (SELECT to_char(c[1], 'YYYY-DD-MM') AS twin) t
    CROSS JOIN LATERAL (SELECT pg_temp.in_window(
        ARRAY[c[1], CASE WHEN pg_input_is_valid(twin, 'date') THEN twin::date END], booked) AS w2) a
    CROSS JOIN LATERAL (SELECT pg_temp.stay_ok(w2, ret) AS s2) b
    WHERE settled_by LIKE '1%' AND depart_text !~ '^\d\d[/.-]\d\d[/.-]'
      AND pg_input_is_valid(twin, 'date') AND twin <> to_char(c[1], 'YYYY-MM-DD')
) x GROUP BY 1 ORDER BY 1;

\echo '6. Reading every date one way: errors among the settled travel dates'
SELECT supplier, style, count(*) AS settled,
       count(*) FILTER (WHERE d <> travel_date) AS wrong,
       count(*) FILTER (WHERE d < booked) AS before_booking
FROM travel CROSS JOIN LATERAL (VALUES ('day first', if_day_first), ('month first', if_month_first)) v(style, d)
WHERE travel_date IS NOT NULL GROUP BY 1, 2 ORDER BY 1, 2;

\echo '7. Effect on A''s season figures (undecided dates left out under evidence)'
SELECT to_char(d, 'YYYY-MM') AS travel_month,
       round(avg(fare) FILTER (WHERE method = 'evidence')) AS evidence,
       round(avg(fare) FILTER (WHERE method = 'day')) AS all_day_first,
       round(avg(fare) FILTER (WHERE method = 'month')) AS all_month_first,
       count(*) FILTER (WHERE method = 'evidence') AS n_evidence,
       count(*) FILTER (WHERE method = 'day') AS n_day_first,
       count(*) FILTER (WHERE method = 'month') AS n_month_first
FROM travel CROSS JOIN LATERAL (VALUES ('evidence', travel_date), ('day', if_day_first), ('month', if_month_first)) v(method, d)
WHERE supplier = 'A' AND d IS NOT NULL
  AND to_char(d, 'YYYY-MM') IN ('2025-12', '2026-03', '2026-05', '2026-12') GROUP BY 1 ORDER BY 1;
SELECT count(*) FILTER (WHERE travel_date < '2025-07-01') AS evidence,
       count(*) FILTER (WHERE if_day_first < '2025-07-01') AS day_first,
       count(*) FILTER (WHERE if_month_first < '2025-07-01') AS month_first
FROM travel WHERE supplier = 'A';

\echo '8. Undecided bookings, and leaving them out against guessing day first'
SELECT supplier, count(*) AS undecided, count(*) FILTER (WHERE return_text = '') AS one_way,
       count(*) FILTER (WHERE (to_char(if_day_first, 'YYYY-MM') IN ('2025-12', '2026-03', '2026-05', '2026-12'))
                           <> (to_char(if_month_first, 'YYYY-MM') IN ('2025-12', '2026-03', '2026-05', '2026-12')))
           AS one_reading_in_peak_month
FROM travel WHERE settled_by LIKE '5%' GROUP BY 1 ORDER BY 1;
SELECT CASE WHEN to_char(coalesce(travel_date, if_day_first), 'YYYY-MM')
                 IN ('2025-12', '2026-03', '2026-05', '2026-12') THEN 'peak months' ELSE 'other months' END AS season,
       round(avg(fare) FILTER (WHERE travel_date IS NOT NULL)) AS a_left_out, round(avg(fare)) AS a_guessed_day_first
FROM travel WHERE supplier = 'A' AND settled_by NOT LIKE '6%' GROUP BY 1 ORDER BY 1 DESC;
