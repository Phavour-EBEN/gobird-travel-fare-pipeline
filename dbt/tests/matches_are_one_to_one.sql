-- Warns about bookings that match more than one booking from the other supplier,
-- such as two customers on the same trip at the same fare. They are not linked,
-- so they may be counted twice until a person has looked.

{{ config(severity='warn') }}

select a_booking_id, b_booking_id
from {{ ref('int_booking_matches') }}
where not is_linked
