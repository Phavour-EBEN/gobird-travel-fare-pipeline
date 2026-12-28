-- F-07: missing and unusable values, and which ones the files can fill.
-- Read-only: uses temporary tables, changes nothing in raw.
-- Uses the bookings and pairs tables built by the F-02 file, so run both in one
-- session, from the project folder in Git Bash (F-02's results print first):
--   cat analysis/f02_bookings_in_both_files.sql analysis/f07_missing_values.sql |
--     docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"'

-- B, one row per booking ID. In bookings, base is already worked out from the
-- total when the printed base fare is missing or zero.
CREATE TEMP TABLE b AS
SELECT k.id, k.airline, k.origin, k.destination, k.cabin, k.pax, k.tax, k.fee, k.fare AS printed_total,
       nullif(pg_temp.amount(r.fare_amount), 0) AS printed_base,   -- TBA, -- and 0 become NULL
       k.base AS filled_base,
       coalesce(k.fare, k.base + k.tax + k.fee) AS filled_total,
       a.destination AS a_destination, a.cabin AS a_cabin
FROM bookings k
JOIN raw.fares_consolidator_b r ON r._line_number = k.line
LEFT JOIN pairs p ON p.b_id = k.id
LEFT JOIN bookings a ON a.supplier = 'A' AND a.id = p.a_id
WHERE k.supplier = 'B';

\echo 'F-07.1 Gaps in B, and how many the files can fill'
SELECT gap, count(*) FILTER (WHERE missing) AS missing, count(*) FILTER (WHERE missing AND fillable) AS can_be_filled
FROM b CROSS JOIN LATERAL (VALUES
    (1, 'total', printed_total IS NULL, filled_total IS NOT NULL),
    (2, 'base fare', printed_base IS NULL, filled_base IS NOT NULL),
    (3, 'destination', destination IS NULL, a_destination IS NOT NULL),
    (4, 'cabin class', cabin IS NULL, a_cabin IS NOT NULL),
    (5, 'passengers', pax IS NULL, false),
    (6, 'taxes or fees', tax IS NULL OR fee IS NULL, false)
) v(n, gap, missing, fillable)
GROUP BY n, gap ORDER BY n;

\echo 'F-07.2 Gaps in A'
SELECT count(*) AS bookings, count(*) FILTER (WHERE cabin IS NULL) AS cabin_class,
       count(*) FILTER (WHERE pax IS NULL) AS passengers, count(*) FILTER (WHERE departs IS NULL) AS travel_date,
       count(*) FILTER (WHERE origin IS NULL OR destination IS NULL OR airline = '') AS route_or_airline
FROM bookings WHERE supplier = 'A';

\echo 'F-07.3 Bookings whose price cannot be worked out'
SELECT id, origin, destination, tax, fee FROM b WHERE filled_total IS NULL;

\echo 'F-07.4 Are the filled base fares believable? Taxes as a share of the base fare'
SELECT printed_base IS NULL AS filled, count(*) AS bookings,
       round(100 * min(tax / filled_base), 1) AS tax_low, round(100 * max(tax / filled_base), 1) AS tax_high
FROM b WHERE filled_base IS NOT NULL GROUP BY 1 ORDER BY 1;

\echo 'F-07.5 Average fare in B: blank totals filled, skipped or read as zero'
SELECT coalesce(airline, 'ALL') AS airline, count(*) FILTER (WHERE printed_total IS NULL) AS blank_totals,
       round(avg(filled_total)) AS filled, round(avg(printed_total)) AS skipped,
       round(avg(coalesce(printed_total, 0))) AS read_as_zero,
       round(100 * (avg(printed_total) / avg(filled_total) - 1), 2) AS skipped_error_pct,
       round(100 * (avg(coalesce(printed_total, 0)) / avg(filled_total) - 1), 2) AS zero_error_pct
FROM b GROUP BY ROLLUP (airline)
ORDER BY airline IS NOT NULL, abs(avg(printed_total) / avg(filled_total) - 1) DESC;

\echo 'F-07.6 Do prices reveal the cabin? B, Dhaka to the Gulf, base fare by known cabin'
SELECT cabin, count(*) AS bookings,
       round(percentile_cont(0.1) WITHIN GROUP (ORDER BY filled_base)::numeric) AS low_tenth,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY filled_base)::numeric) AS middle,
       round(percentile_cont(0.9) WITHIN GROUP (ORDER BY filled_base)::numeric) AS high_tenth
FROM b WHERE cabin IS NOT NULL AND origin = 'DAC' AND destination IN ('DXB', 'DOH', 'RUH', 'JED', 'AUH')
GROUP BY 1 ORDER BY 4;
