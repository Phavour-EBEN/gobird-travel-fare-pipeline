-- Stops the build unless, for each supplier, rows received = bookings counted
-- + rows set aside, and every booking ID is counted once.

with received as (
    select supplier, count(*) as row_count, count(distinct booking_id) as booking_ids
    from {{ ref('int_fares_combined') }}
    group by 1
),

counted as (
    select supplier, count(*) as row_count from {{ ref('int_bookings') }} group by 1
),

set_aside as (
    select supplier, count(*) as row_count from {{ ref('int_rows_set_aside') }} group by 1
)

select
    received.supplier,
    received.row_count as received,
    counted.row_count as counted,
    set_aside.row_count as set_aside,
    received.booking_ids
from received
left join counted using (supplier)
left join set_aside using (supplier)
where received.row_count <> coalesce(counted.row_count, 0) + coalesce(set_aside.row_count, 0)
   or received.booking_ids is distinct from counted.row_count
