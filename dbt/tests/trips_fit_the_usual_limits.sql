-- Warns about trips outside the limits we use to settle unclear dates: travel 1
-- to 120 days after booking, and a stay of 3 to 30 days. Those limits come from
-- the first two files. If real trips start to break them, ADR-004 needs another look.

{{ config(severity='warn') }}

select
    supplier, booking_id, booking_date, travel_date, return_date,
    travel_date - booking_date as days_before_travel,
    return_date - travel_date as days_away
from {{ ref('int_booking_dates') }}
where travel_date - booking_date not between 1 and 120
   or return_date - travel_date not between 3 and 30
