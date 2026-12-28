-- F-09: return dates of 1 June 2025, before any trip in the file had started.
-- Read-only: uses temporary objects, changes nothing in raw.
-- Uses the bookings table built by the first part of the F-02 file, so run both in
-- one session, from the project folder in Git Bash:
--   { sed '/^-- Candidate pairs/,$d' analysis/f02_bookings_in_both_files.sql
--     cat analysis/f09_default_return_date.sql; } |
--     docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"'

-- One row per booking. A date with two readings keeps both in departs and returns.
CREATE TEMP TABLE trips AS
SELECT k.supplier, k.id, k.airline, k.origin, k.destination, k.cabin, k.base, k.fare,
       k.booked, k.departs, k.returns, a.return_date AS printed_return, a.channel,
       coalesce('2025-06-01' = ANY (k.returns), false) AS default_return,
       -- could the trip last 3 to 30 days under any reading of its dates?
       EXISTS (SELECT 1 FROM unnest(k.departs) d, unnest(k.returns) r WHERE r - d BETWEEN 3 AND 30) AS stay_fits,
       -- departure readings that fall 1 to 120 days after booking (the F-03 clue)
       (SELECT count(DISTINCT d) FROM unnest(k.departs) d, unnest(k.booked) b WHERE d - b BETWEEN 1 AND 120) AS departs_that_fit
FROM bookings k
LEFT JOIN raw.fares_consolidator_a a ON k.supplier = 'A' AND a._line_number = k.line;

\echo 'F-09.1 Trips with a return date: does any reading give a stay of 3 to 30 days?'
SELECT supplier, default_return AS returns_1_june_2025, count(*) AS bookings,
       count(*) FILTER (WHERE stay_fits) AS stay_fits,
       count(*) FILTER (WHERE NOT stay_fits AND departs IS NULL) AS travel_date_unreadable,
       count(*) FILTER (WHERE NOT stay_fits AND departs IS NOT NULL) AS stay_impossible
FROM trips WHERE returns IS NOT NULL GROUP BY 1, 2 ORDER BY 1, 2;

\echo 'F-09.2 How 1 June 2025 is written, and how widely it is spread'
SELECT printed_return, count(*) AS bookings FROM trips WHERE default_return GROUP BY 1 ORDER BY 2 DESC;
SELECT count(DISTINCT airline) AS airlines, count(DISTINCT channel) AS channels FROM trips WHERE default_return;

\echo 'F-09.3 Earliest dates in A that have only one reading, leaving out 1 June 2025'
SELECT min(departs[1]) FILTER (WHERE cardinality(departs) = 1) AS first_departure,
       min(returns[1]) FILTER (WHERE cardinality(returns) = 1 AND NOT default_return) AS first_return
FROM trips WHERE supplier = 'A';

\echo 'F-09.4 Are these normal sales? Base fare against the usual one for the route and cabin'
WITH usual AS (
    SELECT origin, destination, cabin, percentile_cont(0.5) WITHIN GROUP (ORDER BY base) AS base
    FROM trips WHERE supplier = 'A' AND fare > 0 GROUP BY 1, 2, 3
)
SELECT count(*) AS bookings,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY 100 * t.base / u.base)::numeric) AS pct_of_usual
FROM trips t JOIN usual u USING (origin, destination, cabin) WHERE t.default_return AND t.fare > 0;

\echo 'F-09.5 Can their travel dates still be used in the season figures?'
SELECT CASE WHEN cardinality(departs) = 1 THEN '1 only one reading'
            WHEN departs_that_fit = 1 THEN '2 settled by the booking date'
            ELSE '3 not settled' END AS travel_date, count(*) AS bookings
FROM trips WHERE default_return GROUP BY 1 ORDER BY 1;

\echo 'F-09.6 Average fare in A if these bookings were deleted'
SELECT round(avg(fare), 2) AS kept, round(avg(fare) FILTER (WHERE NOT default_return), 2) AS deleted
FROM trips WHERE supplier = 'A';

\echo 'F-09.7 Average days away in A, travel dates with one reading'
SELECT round(avg(away), 2) AS date_believed, round(avg(away) FILTER (WHERE NOT default_return), 2) AS set_to_unknown,
       round(avg(away) FILTER (WHERE default_return)) AS these_bookings_alone
FROM (SELECT default_return,
             CASE WHEN default_return THEN '2025-06-01'::date ELSE returns[1] END - departs[1] AS away
      FROM trips WHERE supplier = 'A' AND cardinality(departs) = 1
                   AND (cardinality(returns) = 1 OR default_return)) s;
