-- Fares for each airline on each booking day: how many, and what they add up to.
-- One row per booking date and airline.
--
-- It stores totals and counts, not averages, because averages cannot be combined.
-- One fare of 100,000 on Monday and nine of 50,000 on Tuesday average 55,000, not
-- 75,000. With totals and counts, any period can be worked out correctly.

select
    booking_date,
    airline_code,
    coalesce(airline_name, 'Unknown') as airline_name,

    -- Both suppliers together. A booking that both sent counts once (ADR-003).
    count(*) filter (where is_counted_in_combined) as bookings,
    count(fare) filter (where is_counted_in_combined) as bookings_with_fare,
    coalesce(sum(fare) filter (where is_counted_in_combined), 0) as total_fare,

    -- Each supplier on its own, with all of its bookings and its own fares.
    count(*) filter (where supplier = 'consolidator_a') as a_bookings,
    count(fare) filter (where supplier = 'consolidator_a') as a_bookings_with_fare,
    coalesce(sum(fare) filter (where supplier = 'consolidator_a'), 0) as a_total_fare,

    count(*) filter (where supplier = 'consolidator_b') as b_bookings,
    count(fare) filter (where supplier = 'consolidator_b') as b_bookings_with_fare,
    coalesce(sum(fare) filter (where supplier = 'consolidator_b'), 0) as b_total_fare
from {{ ref('int_bookings_clean') }}
group by 1, 2, 3
