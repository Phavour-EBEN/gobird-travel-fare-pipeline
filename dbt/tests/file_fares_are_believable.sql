-- Stops the figures when the fares in a file are far from the usual, such as
-- fares in paisa or dollars instead of taka. The middle fare of the file is more
-- than 5 times the usual for the same cities and cabin, or less than a fifth. For
-- a file with fewer than 5 fares the limit is 10 times, or a tenth (ADR-022).
-- What to do: runbooks/fares-look-wrong.md.

with fares as (
    select
        supplier, file_name, delivery_id, fare, cabin,
        -- Both directions of a route cost about the same.
        least(origin_code, destination_code) as city_1,
        greatest(origin_code, destination_code) as city_2
    from {{ ref('int_bookings_clean') }}
    where fare is not null
),

usual as (
    select city_1, city_2, cabin, percentile_cont(0.5) within group (order by fare) as usual_fare
    from fares
    group by 1, 2, 3
),

files as (
    select
        fares.supplier, fares.file_name, fares.delivery_id,
        count(*) as fares,
        percentile_cont(0.5) within group (order by fares.fare / usual.usual_fare) as times_usual
    from fares
    inner join usual
        on usual.city_1 is not distinct from fares.city_1
        and usual.city_2 is not distinct from fares.city_2
        and usual.cabin is not distinct from fares.cabin
    group by 1, 2, 3
)

select supplier, file_name, delivery_id, fares, round(times_usual::numeric, 3) as times_the_usual_fare
from files
where times_usual not between 1.0 / case when fares >= 5 then 5 else 10 end
                          and case when fares >= 5 then 5 else 10 end
