-- F-01: booking IDs that appear on more than one row of the same file.
-- Read-only: uses temporary tables, changes nothing in raw.
-- Run from the project folder in Git Bash:
--   docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
--     < analysis/f01_repeated_rows.sql

\pset footer off

-- City spellings in file A, mapped to the airport codes file B uses.
CREATE TEMP TABLE city (spelling text PRIMARY KEY, code text NOT NULL);
INSERT INTO city VALUES
    ('dhaka','DAC'), ('dacca','DAC'), ('chittagong','CGP'), ('chattogram','CGP'),
    ('sylhet','ZYL'), ('coxsbazar','CXB'), ('coxbazar','CXB'), ('dubai','DXB'),
    ('doha','DOH'), ('riyadh','RUH'), ('riyad','RUH'), ('jeddah','JED'),
    ('jedda','JED'), ('abudhabi','AUH'), ('singapore','SIN'), ('colombo','CMB'),
    ('bangkok','BKK'), ('kathmandu','KTM'), ('kualalumpur','KUL'), ('kl','KUL'),
    ('delhi','DEL'), ('newdelhi','DEL'), ('chennai','MAA'), ('madras','MAA'),
    ('kolkata','CCU'), ('calcutta','CCU');

-- Both files in one shape. NULL means "not usable".
-- fare: total fare in taka. Dollar and negative fares (separate findings) and
-- blank totals are left out of the averages, both before and after.
CREATE TEMP TABLE versions AS
SELECT 'A' AS supplier, a.booking_id AS id, a._line_number AS line,
       upper(trim(a.airline_code)) AS airline,
       o.code AS origin, d.code AS destination,
       CASE WHEN a.currency = 'BDT' AND a.total_fare::numeric > 0
            THEN a.total_fare::numeric END AS fare,
       CASE a.passengers WHEN 'one' THEN 1 ELSE nullif(nullif(a.passengers, ''), '0')::int END AS pax,
       (a.depart_date NOT IN ('', 'N/A', '00/00/0000', '31/02/2026'))::int
         + (a.cabin_class <> '')::int AS other_usable,
       to_jsonb(a) - '_file_name' - '_line_number' - '_loaded_at' AS supplier_values
FROM raw.fares_consolidator_a a
LEFT JOIN city o ON o.spelling = regexp_replace(lower(a.origin_city), '[^a-z]', '', 'g')
LEFT JOIN city d ON d.spelling = regexp_replace(lower(a.destination_city), '[^a-z]', '', 'g')
UNION ALL
SELECT 'B', b.ref, b._line_number, b.carrier, b."from",
       CASE WHEN b."to" NOT IN ('', 'XXX', 'N/A') THEN b."to" END,
       nullif(regexp_replace(b.grand_total, 'BDT|,|/-|\s', '', 'g'), '')::numeric,
       CASE b.pax WHEN 'two' THEN 2 WHEN '1 adult' THEN 1
                  ELSE nullif(nullif(b.pax, ''), '0')::int END,
       (coalesce(nullif(regexp_replace(b.fare_amount, '[^0-9.]', '', 'g'), ''), '0')::numeric > 0)::int
         + (b.grand_total <> '')::int,
       to_jsonb(b) - '_file_name' - '_line_number' - '_loaded_at'
FROM raw.fares_consolidator_b b;

-- The rule. A known destination comes first, because a missing amount can be
-- worked out from the other amounts but a missing destination cannot.
-- The line number breaks ties, so the same input always keeps the same row.
CREATE TEMP TABLE ranked AS
SELECT *,
       other_usable + (pax IS NOT NULL)::int AS usable,
       row_number() OVER (
           PARTITION BY supplier, id
           ORDER BY (destination IS NOT NULL) DESC,
                    other_usable + (pax IS NOT NULL)::int DESC,
                    line DESC
       ) AS version_rank
FROM versions;

CREATE TEMP TABLE set_aside AS
SELECT x.supplier, x.id, k.line AS kept_line, x.line AS aside_line,
       CASE WHEN x.supplier_values = k.supplier_values THEN 'exact_copy'
            WHEN x.usable > k.usable                   THEN 'complementary_versions'
            WHEN x.pax <> k.pax                        THEN 'conflicting_versions'
            WHEN x.usable < k.usable
              OR (x.destination IS NULL AND k.destination IS NOT NULL)
                                                       THEN 'less_complete_version'
            ELSE 'unexplained' END AS reason,
       (SELECT string_agg(format('%s: [%s] kept [%s]', e.key, x.supplier_values ->> e.key, e.value), '; ')
        FROM jsonb_each_text(k.supplier_values) e
        WHERE x.supplier_values ->> e.key IS DISTINCT FROM e.value) AS differences
FROM ranked x
JOIN ranked k ON k.supplier = x.supplier AND k.id = x.id AND k.version_rank = 1
WHERE x.version_rank > 1;

\echo '1. Reconciliation: received = kept + set aside, and one kept row per ID'
SELECT r.supplier, count(*) AS received,
       count(*) FILTER (WHERE version_rank = 1) AS kept,
       (SELECT count(*) FROM set_aside s WHERE s.supplier = r.supplier) AS set_aside,
       count(*) = count(*) FILTER (WHERE version_rank = 1)
         + (SELECT count(*) FROM set_aside s WHERE s.supplier = r.supplier) AS balances,
       count(*) FILTER (WHERE version_rank = 1) = count(DISTINCT id) AS one_row_per_id
FROM ranked r GROUP BY 1 ORDER BY 1;

\echo '2. Why rows were set aside'
SELECT supplier, reason, count(*) FROM set_aside GROUP BY 1, 2 ORDER BY 1, 2;

\echo '3. Versions that need a person to look'
SELECT supplier, id, kept_line, aside_line, reason, differences
FROM set_aside WHERE reason NOT IN ('exact_copy', 'less_complete_version') ORDER BY id;

\echo '4. Average fare by supplier, every row against one row per ID'
SELECT coalesce(supplier, 'A+B') AS supplier,
       round(avg(fare), 2) AS every_row,
       round(avg(fare) FILTER (WHERE version_rank = 1), 2) AS once_per_id
FROM ranked GROUP BY ROLLUP (supplier) ORDER BY 1;

\echo '5. Airlines whose average moves most'
SELECT coalesce(supplier, 'A+B') AS supplier, airline,
       round(avg(fare)) AS every_row,
       round(avg(fare) FILTER (WHERE version_rank = 1)) AS once_per_id,
       round(100 * (avg(fare) / avg(fare) FILTER (WHERE version_rank = 1) - 1), 2) AS error_pct
FROM ranked GROUP BY airline, GROUPING SETS ((supplier), ())
ORDER BY abs(avg(fare) / avg(fare) FILTER (WHERE version_rank = 1) - 1) DESC LIMIT 5;

\echo '6. Routes, both suppliers (rows with no usable destination left out)'
CREATE TEMP TABLE routes AS
SELECT origin || '-' || destination AS route, count(*) AS every_row,
       count(*) FILTER (WHERE version_rank = 1) AS once_per_id,
       rank() OVER (ORDER BY count(*) DESC) AS rank_every_row,
       rank() OVER (ORDER BY count(*) FILTER (WHERE version_rank = 1) DESC) AS rank_once_per_id
FROM ranked WHERE destination IS NOT NULL GROUP BY 1;
SELECT * FROM routes ORDER BY rank_once_per_id LIMIT 5;
SELECT count(*) AS routes, count(*) FILTER (WHERE rank_every_row <> rank_once_per_id) AS rank_changed,
       min(rank_once_per_id) FILTER (WHERE rank_every_row <> rank_once_per_id) AS highest_rank_changed
FROM routes;
