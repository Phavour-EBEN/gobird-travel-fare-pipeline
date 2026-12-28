-- F-04: fares in dollars. F-05: negative fares.
-- Read-only: uses temporary tables, changes nothing in raw.
-- Run from the project folder in Git Bash:
--   docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
--     < analysis/f04_f05_dollar_and_negative_fares.sql

\pset footer off

CREATE TEMP TABLE city (spelling text PRIMARY KEY, code text NOT NULL);
INSERT INTO city VALUES
    ('dhaka','DAC'), ('dacca','DAC'), ('chittagong','CGP'), ('chattogram','CGP'),
    ('sylhet','ZYL'), ('coxsbazar','CXB'), ('coxbazar','CXB'), ('dubai','DXB'),
    ('doha','DOH'), ('riyadh','RUH'), ('riyad','RUH'), ('jeddah','JED'),
    ('jedda','JED'), ('abudhabi','AUH'), ('singapore','SIN'), ('colombo','CMB'),
    ('bangkok','BKK'), ('kathmandu','KTM'), ('kualalumpur','KUL'), ('kl','KUL'),
    ('delhi','DEL'), ('newdelhi','DEL'), ('chennai','MAA'), ('madras','MAA'),
    ('kolkata','CCU'), ('calcutta','CCU');

-- Consolidator A, one row per booking ID (the F-01 rule).
CREATE TEMP TABLE a AS
SELECT DISTINCT ON (booking_id)
       booking_id AS id, upper(trim(airline_code)) AS airline,
       o.code AS origin, d.code AS destination, nullif(cabin_class, '') AS cabin,
       base_fare::numeric AS base, taxes::numeric AS tax, surcharges::numeric AS fee,
       total_fare::numeric AS total, currency, currency <> 'BDT' AS in_dollars,
       total_fare::numeric < 0 AS negative
FROM raw.fares_consolidator_a
LEFT JOIN city o ON o.spelling = regexp_replace(lower(origin_city), '[^a-z]', '', 'g')
LEFT JOIN city d ON d.spelling = regexp_replace(lower(destination_city), '[^a-z]', '', 'g')
ORDER BY booking_id,
         (depart_date NOT IN ('', 'N/A', '00/00/0000', '31/02/2026'))::int
           + (cabin_class <> '')::int + (passengers NOT IN ('', '0'))::int DESC,
         _line_number DESC;

-- The usual price: median positive taka total for the same route and cabin.
CREATE TEMP TABLE usual AS
SELECT origin, destination, cabin, percentile_cont(0.5) WITHIN GROUP (ORDER BY total)::numeric AS price
FROM a WHERE NOT in_dollars AND NOT negative GROUP BY 1, 2, 3;

\echo '1. Currency and sign in A'
SELECT currency, negative, count(*) AS bookings, min(abs(total)) AS smallest, max(abs(total)) AS largest
FROM a GROUP BY 1, 2 ORDER BY 1, 2;

\echo '2. The same check on B (expect none)'
SELECT count(DISTINCT _line_number) FILTER (WHERE ccy <> 'BDT') AS not_taka,
       count(DISTINCT _line_number) FILTER (WHERE amount ~ '^\s*(BDT)?\s*-\s*[0-9]') AS negative
FROM raw.fares_consolidator_b
CROSS JOIN LATERAL (VALUES (fare_amount), (tax_amount), (fee_amount), (grand_total)) v(amount);

\echo '3. F-04: usual taka price divided by the dollar total'
SELECT count(*) AS compared,
       round(percentile_cont(0.25) WITHIN GROUP (ORDER BY price / total)::numeric) AS lower_quarter,
       round(percentile_cont(0.50) WITHIN GROUP (ORDER BY price / total)::numeric) AS middle,
       round(percentile_cont(0.75) WITHIN GROUP (ORDER BY price / total)::numeric) AS upper_quarter
FROM a JOIN usual USING (origin, destination, cabin) WHERE in_dollars;

\echo '4. F-05: signs, arithmetic and size'
SELECT count(*) AS negative_bookings, count(*) FILTER (WHERE base < 0) AS base_negative,
       count(*) FILTER (WHERE tax > 0 AND fee > 0) AS tax_and_fee_positive,
       count(*) FILTER (WHERE abs(total + abs(base) + tax + fee) <= 0.02) AS total_is_minus_full_price,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY abs(total) / price)::numeric, 2) AS size_against_usual
FROM a LEFT JOIN usual USING (origin, destination, cabin) WHERE negative;

\echo '5. F-05: negatives with a positive booking on the same airline, route and base fare'
SELECT count(DISTINCT n.id) AS with_possible_original
FROM a n JOIN a p ON n.negative AND NOT p.negative AND p.airline = n.airline
    AND p.origin = n.origin AND p.destination = n.destination AND abs(p.base + n.base) <= 2;

\echo '6. Average fare in A under each treatment'
SELECT v.n, v.treatment, count(v.fare) AS fares, round(avg(v.fare)) AS average,
       round(100 * (avg(v.fare) / (SELECT avg(total) FROM a WHERE NOT in_dollars AND NOT negative) - 1), 2) AS difference_pct
FROM a CROSS JOIN LATERAL (VALUES
    (1, 'both left out (working rule)', CASE WHEN NOT in_dollars AND NOT negative THEN total END),
    (2, 'dollars read as taka, negatives out', CASE WHEN NOT negative THEN total END),
    (3, 'negatives kept, dollars out', CASE WHEN NOT in_dollars THEN total END),
    (4, 'both ignored', total),
    (5, 'dollars converted at 110', CASE WHEN NOT negative THEN total * CASE WHEN in_dollars THEN 110 ELSE 1 END END),
    (6, 'dollars converted at 130', CASE WHEN NOT negative THEN total * CASE WHEN in_dollars THEN 130 ELSE 1 END END),
    (7, 'negatives made positive', CASE WHEN NOT in_dollars THEN abs(total) END)
) v(n, treatment, fare)
GROUP BY 1, 2 ORDER BY 1;

\echo '7. Effect of each problem on every airline, hardest hit first'
SELECT airline, count(*) FILTER (WHERE in_dollars) AS dollars, count(*) FILTER (WHERE negative) AS negatives,
       round(avg(total) FILTER (WHERE NOT in_dollars AND NOT negative)) AS both_left_out,
       round(100 * (avg(total) FILTER (WHERE NOT negative) / avg(total) FILTER (WHERE NOT in_dollars AND NOT negative) - 1), 2) AS dollar_error_pct,
       round(100 * (avg(total) FILTER (WHERE NOT in_dollars) / avg(total) FILTER (WHERE NOT in_dollars AND NOT negative) - 1), 2) AS negative_error_pct
FROM a GROUP BY 1 ORDER BY least(avg(total) FILTER (WHERE NOT negative), avg(total) FILTER (WHERE NOT in_dollars))
    / avg(total) FILTER (WHERE NOT in_dollars AND NOT negative);
