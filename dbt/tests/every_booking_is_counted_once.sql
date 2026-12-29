-- Stops the build unless every supplier booking is in int_bookings_counted_once
-- exactly once: as the counted row, or as the B booking beside it.

with counted as (
    select supplier, booking_id from {{ ref('int_bookings_counted_once') }}
    union all
    select 'consolidator_b', matching_b_booking_id
    from {{ ref('int_bookings_counted_once') }}
    where matching_b_booking_id is not null
),

times_counted as (
    select supplier, booking_id, count(*) as times from counted group by 1, 2
)

select supplier, booking_id, coalesce(times_counted.times, 0) as times
from {{ ref('int_bookings') }} as bookings
full join times_counted using (supplier, booking_id)
where times_counted.times is distinct from 1 or bookings.booking_id is null
