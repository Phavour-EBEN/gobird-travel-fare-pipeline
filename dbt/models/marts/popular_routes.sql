-- Rafiq's second figure: the most popular routes, from both suppliers together
-- and from each one on its own. One row per route.
--
-- Each direction is its own route (ADR-016). To see both directions together,
-- add up the rows that share a city_pair.

with counted as (
    select
        -- A route needs both ends. Without one, the booking counts under Unknown.
        case when destination_code is not null then origin_code end as origin_code,
        case when origin_code is not null then destination_code end as destination_code,

        -- Both suppliers together. A booking that both sent counts once (ADR-003).
        count(*) filter (where is_counted_in_combined) as bookings,
        count(*) filter (where supplier = 'consolidator_a') as a_bookings,
        count(*) filter (where supplier = 'consolidator_b') as b_bookings,
        count(matching_b_booking_id) as bookings_sent_by_both
    from {{ ref('int_bookings_clean') }}
    group by 1, 2
)

select
    -- Unknown is not a route, so it has no rank.
    case when counted.origin_code is not null
        then rank() over (partition by counted.origin_code is null order by counted.bookings desc)
    end as popularity_rank,
    coalesce(origin.city || ' to ' || destination.city, 'Unknown') as route,
    least(origin.city, destination.city) || ' - ' || greatest(origin.city, destination.city) as city_pair,
    counted.origin_code,
    counted.destination_code,
    counted.bookings,
    round(100.0 * counted.bookings / sum(counted.bookings) over (), 2) as share_of_bookings_pct,
    counted.a_bookings,
    counted.b_bookings,
    counted.bookings_sent_by_both
from counted
left join {{ ref('airports') }} as origin on origin.airport_code = counted.origin_code
left join {{ ref('airports') }} as destination on destination.airport_code = counted.destination_code
