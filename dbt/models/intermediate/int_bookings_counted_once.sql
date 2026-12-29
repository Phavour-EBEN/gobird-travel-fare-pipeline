-- One row per real booking. When both suppliers sent it, A's row is counted and
-- B's ID is kept beside it (ADR-003). Combined figures start from this list. A
-- supplier's own average starts from int_bookings, which has all its bookings.

with linked as (
    select * from {{ ref('int_booking_matches') }} where is_linked
)

select
    bookings.supplier,
    bookings.booking_id,
    linked_a.b_booking_id as matching_b_booking_id
from {{ ref('int_bookings') }} as bookings
left join linked as linked_a
    on bookings.supplier = 'consolidator_a' and linked_a.a_booking_id = bookings.booking_id
left join linked as linked_b
    on bookings.supplier = 'consolidator_b' and linked_b.b_booking_id = bookings.booking_id
where linked_b.b_booking_id is null  -- B's half of a pair is counted through A's row
