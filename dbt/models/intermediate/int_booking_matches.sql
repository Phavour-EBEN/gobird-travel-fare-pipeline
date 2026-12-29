-- Bookings that both suppliers sent (ADR-003). Each supplier uses its own IDs, so
-- a match is found from the details of the trip.
--
-- Every run compares all the bookings we hold, so it does not matter which
-- supplier's file arrives first.

with a as (
    select * from {{ ref('int_bookings') }} where supplier = 'consolidator_a'
),

b as (
    select
        *,
        -- A missing base fare is worked out from the other amounts.
        coalesce(base_fare, printed_total - taxes - fees) as known_base_fare
    from {{ ref('int_bookings') }}
    where supplier = 'consolidator_b'
),

-- One line per possible booking date, so PostgreSQL can look the date up instead
-- of comparing every A booking with every B booking. Without "materialized" it
-- compares them all anyway, which is far too slow for a file ten times bigger.
a_by_date as materialized (
    select a.*, possible_date from a cross join lateral unnest(booking_dates) as possible_date
),

b_by_date as materialized (
    select b.*, possible_date from b cross join lateral unnest(booking_dates) as possible_date
),

-- "distinct" because two bookings can share both of their possible dates.
matches as (
    select distinct
        a.booking_id as a_booking_id,
        b.booking_id as b_booking_id
    from a_by_date as a
    inner join b_by_date as b
        on a.airline_code = b.airline_code
        and a.origin_code = b.origin_code
        and a.possible_date = b.possible_date
    where a.travel_dates && b.travel_dates
        and (a.return_dates && b.return_dates or (a.return_dates is null and b.return_dates is null))
        and abs(a.base_fare - b.known_base_fare) <= 2  -- B rounds some amounts
        -- A destination or passenger count may be missing, but must not disagree.
        and coalesce(a.destination_code = b.destination_code, true)
        and coalesce(a.passengers = b.passengers, true)
)

select
    a_booking_id,
    b_booking_id,
    -- With two possible partners we cannot tell which is right, so we link neither.
    count(*) over (partition by a_booking_id) = 1
        and count(*) over (partition by b_booking_id) = 1 as is_linked
from matches
