-- Final figures: every rule from F-01 to F-09 applied together, and checks on
-- things that look wrong but may not be.
-- Read-only: uses temporary objects, changes nothing in raw.
-- Uses the tables that the F-02 and F-03 files build before their first result.
-- Run from the project folder in Git Bash:
--   { sed '/^\\echo/,$d' analysis/f02_bookings_in_both_files.sql
--     echo 'DROP FUNCTION pg_temp.readings(text);'      # F-03 defines its own
--     sed '/^\\echo/,$d' analysis/f03_two_reading_dates.sql
--     cat analysis/final_figures.sql; } |
--     docker compose exec -T postgres sh -c \
--     'psql -v ON_ERROR_STOP=1 -q -U "$POSTGRES_USER" -d "$POSTGRES_DB"'

-- One row per booking ID. fare is NULL when the booking has no usable price.
CREATE TEMP TABLE final AS
SELECT s.*,
       CASE WHEN supplier = 'A' THEN printed_total ELSE coalesce(printed_total, parts) END AS filled,   -- F-07
       CASE WHEN supplier = 'B' THEN coalesce(printed_total, parts)
            WHEN printed_total IS NOT NULL THEN parts END AS fare,                                      -- F-06
       CASE WHEN travel_date BETWEEN '2025-12-15' AND '2026-01-05' THEN '1 winter holidays'
            WHEN travel_date BETWEEN '2026-03-15' AND '2026-03-26' THEN '2 Eid al-Fitr'
            WHEN travel_date BETWEEN '2026-05-22' AND '2026-06-02' THEN '3 Eid al-Adha'
            WHEN travel_date IS NOT NULL THEN '4 all other days' END AS peak,
       coalesce(origin IN ('DAC', 'CGP', 'ZYL', 'CXB')
                AND destination IN ('DAC', 'CGP', 'ZYL', 'CXB'), false) AS domestic
FROM (
    SELECT k.supplier, k.id, k.airline, k.origin, k.destination, k.cabin, k.pax, k.base,
           coalesce(a.total_fare::numeric, k.fare) AS any_total,   -- as printed, any currency or sign
           k.fare AS printed_total,                                -- positive taka only (F-04, F-05)
           k.base + k.tax + k.fee AS parts,
           t.travel_date, t.return_text = '' AS no_return,
           p.b_id IS NOT NULL AS in_b_pair
    FROM bookings k
    JOIN travel t ON t.supplier = k.supplier AND t.id = k.id
    LEFT JOIN raw.fares_consolidator_a a ON k.supplier = 'A' AND a._line_number = k.line
    LEFT JOIN pairs p ON k.supplier = 'B' AND p.b_id = k.id
) s;

\echo '1. Bookings behind each figure (each pair counted once)'
SELECT count(*) AS bookings, count(fare) AS with_a_price, count(destination) AS with_a_route,
       count(travel_date) AS with_a_travel_date,
       count(*) FILTER (WHERE travel_date IS NOT NULL AND fare IS NOT NULL) AS with_date_and_price
FROM final WHERE NOT in_b_pair;

\echo '2. The combined average fare, one rule at a time'
SELECT step, count(amount) AS priced, round(avg(amount), 2) AS average FROM (
    SELECT '0 every row as printed' AS step, total_fare::numeric AS amount FROM raw.fares_consolidator_a
    UNION ALL SELECT '0 every row as printed', pg_temp.amount(grand_total) FROM raw.fares_consolidator_b
    UNION ALL SELECT '1 one row per booking ID (F-01)', any_total FROM final
    UNION ALL SELECT '2 pairs counted once (F-02)', any_total FROM final WHERE NOT in_b_pair
    UNION ALL SELECT '3 dollar and negative fares left out (F-04, F-05)', printed_total FROM final WHERE NOT in_b_pair
    UNION ALL SELECT '4 blank totals worked out (F-07)', filled FROM final WHERE NOT in_b_pair
    UNION ALL SELECT '5 parts used where totals disagree (F-06)', fare FROM final WHERE NOT in_b_pair
) s GROUP BY 1 ORDER BY 1;

\echo '3. Final average fare by supplier (each supplier keeps its own total for a pair)'
SELECT supplier, count(fare) AS priced, round(avg(fare), 2) AS average FROM final GROUP BY 1 ORDER BY 1;

\echo '4. Final average fare by airline'
SELECT airline, count(*) AS bookings, count(fare) AS priced, round(avg(fare)) AS average
FROM final WHERE NOT in_b_pair GROUP BY 1 ORDER BY 4 DESC;

-- Price against the usual one for the same route and cabin, so that a change in
-- where people fly is not mistaken for a change in price. 100 = usual.
CREATE TEMP TABLE compared AS
SELECT f.*, 100 * f.base / u.base AS price_index
FROM final f JOIN (
    SELECT origin, destination, cabin, percentile_cont(0.5) WITHIN GROUP (ORDER BY base) AS base
    FROM final WHERE supplier = 'A' AND fare IS NOT NULL GROUP BY 1, 2, 3
) u USING (origin, destination, cabin)
WHERE f.supplier = 'A' AND f.fare IS NOT NULL;

\echo '5. High fares: are they the holidays? A, price against the usual one (100)'
SELECT peak, count(*) AS bookings,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY price_index))::numeric) AS all_routes,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY price_index) FILTER (WHERE domestic))::numeric) AS within_bangladesh,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY price_index) FILTER (WHERE NOT domestic))::numeric) AS abroad
FROM compared WHERE peak IS NOT NULL GROUP BY 1 ORDER BY 1;
SELECT min(price) AS lowest_airline_in_peaks, max(price) AS highest_airline_in_peaks FROM (
    SELECT airline, round((percentile_cont(0.5) WITHIN GROUP (ORDER BY price_index))::numeric) AS price
    FROM compared WHERE peak < '4' GROUP BY 1) x;
SELECT count(*) AS dearest, count(*) FILTER (WHERE peak < '4') AS in_a_holiday_period, max(fare) AS highest_fare
FROM (SELECT peak, fare FROM final WHERE supplier = 'A' AND travel_date IS NOT NULL AND fare IS NOT NULL
      ORDER BY fare DESC, id LIMIT 100) x;

\echo '6. Where each holiday price rise starts and stops: the day before, first, last and day after'
SELECT travel_date, count(*) AS bookings,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY price_index))::numeric) AS price
FROM compared WHERE travel_date IN ('2025-12-14', '2025-12-15', '2026-01-05', '2026-01-06', '2026-03-14', '2026-03-15',
                                    '2026-03-26', '2026-03-27', '2026-05-21', '2026-05-22', '2026-06-02', '2026-06-03')
GROUP BY 1 ORDER BY 1;

\echo '7. Blank return dates: share, range across A''s airlines, and price against trips with a return'
SELECT supplier, count(*) FILTER (WHERE no_return) AS blank, round(100.0 * avg(no_return::int), 1) AS pct
FROM final GROUP BY 1 ORDER BY 1;
SELECT min(pct) AS lowest_airline_pct, max(pct) AS highest_airline_pct
FROM (SELECT round(100.0 * avg(no_return::int), 1) AS pct FROM final WHERE supplier = 'A' GROUP BY airline) x;
SELECT no_return, round((percentile_cont(0.5) WITHIN GROUP (ORDER BY price_index))::numeric) AS price
FROM compared GROUP BY 1 ORDER BY 1;

\echo '8. Is the total for one passenger or for all of them? Price by number of passengers'
SELECT pax, count(*) AS bookings, round((percentile_cont(0.5) WITHIN GROUP (ORDER BY price_index))::numeric) AS price
FROM compared WHERE pax IS NOT NULL GROUP BY 1 ORDER BY 1;

\echo '9. Flights within Bangladesh sold under foreign airlines'
SELECT count(*) AS bookings,
       count(*) FILTER (WHERE domestic AND foreign_airline) AS foreign_within_bangladesh,
       count(*) FILTER (WHERE domestic) AS all_within_bangladesh,
       round(avg(fare) FILTER (WHERE foreign_airline)) AS foreign_average,
       round(avg(fare) FILTER (WHERE foreign_airline AND NOT domestic)) AS foreign_average_without_them
FROM (SELECT *, airline NOT IN ('BG', 'BS', 'VQ') AS foreign_airline FROM final WHERE NOT in_b_pair) x;

\echo '10. Are booking IDs missing? An unbroken run has as many IDs as bookings'
SELECT supplier, min(id) AS first_id, max(id) AS last_id, count(*) AS bookings,
       max(right(id, 5)::int + CASE supplier WHEN 'A' THEN 100000 * substr(id, 3, 1)::int ELSE 0 END)
         - min(right(id, 5)::int + CASE supplier WHEN 'A' THEN 100000 * substr(id, 3, 1)::int ELSE 0 END) + 1 AS ids_in_run
FROM final GROUP BY 1 ORDER BY 1;

\echo '11. Travel months at each end of A''s file'
SELECT to_char(travel_date, 'YYYY-MM') AS travel_month, count(*) AS bookings
FROM final WHERE supplier = 'A' AND travel_date IS NOT NULL GROUP BY 1 ORDER BY 1;
