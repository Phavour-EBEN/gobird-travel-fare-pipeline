-- F-06: bookings whose printed total is not base + taxes + fees.
-- Read-only: uses temporary tables, changes nothing in raw.
-- Run from the project folder in Git Bash:
--   docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
--     < analysis/f06_totals_that_do_not_add_up.sql

\pset footer off

-- Consolidator A, one row per booking ID (the F-01 rule). Negative fares are a
-- separate finding (F-05) and are left out. Dollar fares stay in, because their
-- parts and total are in the same currency.
CREATE TEMP TABLE a AS
SELECT *, base + tax + fee AS parts, abs(total - (base + tax + fee)) > 0.02 AS mismatch
FROM (
    SELECT DISTINCT ON (booking_id)
           booking_id AS id, upper(trim(airline_code)) AS airline, currency,
           base_fare::numeric AS base, taxes::numeric AS tax,
           surcharges::numeric AS fee, total_fare::numeric AS total
    FROM raw.fares_consolidator_a
    ORDER BY booking_id,
             (depart_date NOT IN ('', 'N/A', '00/00/0000', '31/02/2026'))::int
               + (cabin_class <> '')::int + (passengers NOT IN ('', '0'))::int DESC,
             _line_number DESC
) x
WHERE total > 0;

\echo '1. How many bookings do not add up'
SELECT mismatch, count(*) AS bookings, count(*) FILTER (WHERE currency <> 'BDT') AS in_dollars,
       count(*) FILTER (WHERE total < base) AS total_below_base
FROM a GROUP BY 1 ORDER BY 1;

\echo '2. The pattern: total = base x one of four numbers, to within 0.01'
SELECT round(total / base, 2) AS multiple, count(*) AS bookings,
       count(*) FILTER (WHERE abs(total - base * round(total / base, 2)) <= 0.011) AS exact,
       round(100 * (sum(total) / sum(parts) - 1), 1) AS total_against_parts_pct
FROM a WHERE mismatch GROUP BY 1 ORDER BY 1;

\echo '3. Could that be chance? The same test on bookings that do add up (base above 10,000)'
SELECT count(*) AS bookings,
       count(*) FILTER (WHERE round(total / base, 2) IN (0.75, 0.90, 1.15, 1.30)
                          AND abs(total - base * round(total / base, 2)) <= 0.011) AS match_the_pattern
FROM a WHERE NOT mismatch AND base > 10000;

\echo '4. Do the parts look normal? Taxes and fees as a share of the base fare'
SELECT mismatch, round(100 * min(tax / base), 1) AS tax_low,
       round(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY tax / base)::numeric, 1) AS tax_middle,
       round(100 * max(tax / base), 1) AS tax_high, round(100 * min(fee / base), 1) AS fee_low,
       round(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY fee / base)::numeric, 1) AS fee_middle,
       round(100 * max(fee / base), 1) AS fee_high
FROM a GROUP BY 1 ORDER BY 1;

\echo '5. Average fare in A, positive taka fares'
SELECT coalesce(airline, 'ALL') AS airline, count(*) FILTER (WHERE mismatch) AS mismatches,
       round(avg(total)) AS printed_total, round(avg(parts)) AS sum_of_parts,
       round(avg(total) FILTER (WHERE NOT mismatch)) AS mismatches_left_out,
       round(100 * (avg(total) / avg(parts) - 1), 2) AS printed_error_pct
FROM a WHERE currency = 'BDT' GROUP BY ROLLUP (airline)
ORDER BY airline IS NOT NULL, abs(avg(total) / avg(parts) - 1) DESC;

-- Consolidator B, one row per booking ID.
CREATE TEMP TABLE b AS
SELECT DISTINCT ON (ref) ref, carrier,
       nullif(regexp_replace(fare_amount, '[^0-9.]', '', 'g'), '')::numeric AS base,
       nullif(regexp_replace(tax_amount, '[^0-9.]', '', 'g'), '')::numeric AS tax,
       nullif(regexp_replace(fee_amount, '[^0-9.]', '', 'g'), '')::numeric AS fee,
       nullif(regexp_replace(grand_total, '[^0-9.]', '', 'g'), '')::numeric AS total
FROM raw.fares_consolidator_b
ORDER BY ref, ("to" NOT IN ('', 'XXX', 'N/A')) DESC,
         (coalesce(nullif(regexp_replace(fare_amount, '[^0-9.]', '', 'g'), ''), '0')::numeric > 0)::int
           + (grand_total <> '')::int + (pax NOT IN ('', '0'))::int DESC,
         _line_number DESC;

\echo '6. B: differences are only rounding (bookings with a base fare and a total)'
SELECT count(*) AS bookings, count(*) FILTER (WHERE abs(total - base - tax - fee) <= 0.02) AS exact,
       count(*) FILTER (WHERE abs(total - base - tax - fee) > 0.02) AS not_exact,
       max(abs(total - base - tax - fee)) AS largest_difference
FROM b WHERE base > 0 AND total IS NOT NULL;

\echo '7. Mismatched bookings that B also holds (F-02 pairs)'
SELECT a.id, b.ref, a.base AS a_base, b.base AS b_base, a.parts AS a_parts, a.total AS a_total, b.total AS b_total
FROM a JOIN b ON a.mismatch AND b.ref BETWEEN 'FA-92372' AND 'FA-92531'
    AND b.carrier = a.airline AND abs(b.base - a.base) <= 2
ORDER BY 1;
