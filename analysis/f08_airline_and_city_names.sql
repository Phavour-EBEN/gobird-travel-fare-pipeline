-- F-08: the same airline or city written in many ways.
-- Read-only: uses temporary tables, changes nothing in raw.
-- Uses the city, bookings and pairs tables built by the F-02 file, so run both in
-- one session, from the project folder in Git Bash (F-02's results print first):
--   cat analysis/f02_bookings_in_both_files.sql analysis/f08_airline_and_city_names.sql |
--     docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"'

-- Every booking once (a pair from F-02 counts once, as A's row), with its names
-- as printed, with only the typing tidied, and matched to one airport code.
CREATE TEMP TABLE named AS
SELECT k.supplier, k.origin, k.destination, k.airline,
       coalesce(a.airline_code, b.carrier) AS printed_code,
       coalesce(a.airline_name, b.carrier) AS printed_name,
       coalesce(a.origin_city, b."from") || ' > ' || coalesce(a.destination_city, b."to") AS printed_route,
       regexp_replace(lower(coalesce(a.origin_city, b."from")), '[^a-z]', '', 'g') || ' > ' ||
       regexp_replace(lower(coalesce(a.destination_city, b."to")), '[^a-z]', '', 'g') AS tidied_route,
       k.origin || ' > ' || k.destination AS route
FROM bookings k
LEFT JOIN raw.fares_consolidator_a a ON k.supplier = 'A' AND a._line_number = k.line
LEFT JOIN raw.fares_consolidator_b b ON k.supplier = 'B' AND b._line_number = k.line
WHERE k.supplier = 'A' OR NOT EXISTS (SELECT 1 FROM pairs p WHERE p.b_id = k.id);

\echo 'F-08.1 Different labels before and after matching (known destinations only)'
SELECT count(*) AS bookings, count(DISTINCT printed_code) AS printed_codes,
       count(DISTINCT printed_name) AS printed_names, count(DISTINCT airline) AS airlines,
       count(DISTINCT printed_route) AS printed_routes, count(DISTINCT tidied_route) AS tidied_routes,
       count(DISTINCT route) AS routes
FROM named WHERE route IS NOT NULL;

\echo 'F-08.2 Airlines in A: every printed name, by cleaned code'
SELECT upper(trim(airline_code)) AS airline, count(DISTINCT airline_code) AS code_spellings,
       string_agg(DISTINCT airline_name, ' | ') AS names
FROM raw.fares_consolidator_a GROUP BY 1 ORDER BY 1;

\echo 'F-08.3 Airline names that appear under more than one code (should be none)'
SELECT regexp_replace(lower(airline_name), '[^a-z]', '', 'g') AS name, count(DISTINCT upper(trim(airline_code))) AS codes
FROM raw.fares_consolidator_a GROUP BY 1 HAVING count(DISTINCT upper(trim(airline_code))) > 1;

\echo 'F-08.4 Cities in A: every printed spelling, by airport code (no code = not in the lookup)'
SELECT c.code, count(*) AS uses, string_agg(DISTINCT quote_literal(v.printed), ' ') AS spellings
FROM raw.fares_consolidator_a a
CROSS JOIN LATERAL (VALUES (a.origin_city), (a.destination_city)) v(printed)
LEFT JOIN city c ON c.spelling = regexp_replace(lower(v.printed), '[^a-z]', '', 'g')
GROUP BY 1 ORDER BY 1 NULLS FIRST;

\echo 'F-08.5 Airport codes in B that the lookup does not contain (should be placeholders only)'
SELECT quote_literal(v.printed) AS printed, count(*) AS uses
FROM raw.fares_consolidator_b b CROSS JOIN LATERAL (VALUES (b."from"), (b."to")) v(printed)
WHERE v.printed NOT IN (SELECT code FROM city) GROUP BY 1 ORDER BY 1;

\echo 'F-08.6 Most popular routes, counted three ways: the top six of each'
WITH counted AS (
    SELECT v.n, v.method, v.label, count(*) AS bookings,
           row_number() OVER (PARTITION BY v.n ORDER BY count(*) DESC, v.label) AS place
    FROM named CROSS JOIN LATERAL (VALUES
        (1, 'as printed', printed_route), (2, 'typing tidied', tidied_route), (3, 'matched', route)
    ) v(n, method, label)
    WHERE route IS NOT NULL
    GROUP BY 1, 2, 3
)
SELECT method, place, label, bookings FROM counted WHERE place <= 6 ORDER BY n, place;

\echo 'F-08.7 Is the first place safe? Bookings with no known destination, by origin'
SELECT origin, count(*) AS unknown_destination FROM named WHERE destination IS NULL GROUP BY 1 ORDER BY 2 DESC;
