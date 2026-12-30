-- Warns when people have booked trips after the last holiday in holiday_periods.
-- Without the next holiday in the list, its fares would look like normal ones.
-- To fix it, add the next Eid or winter holidays to seeds/holiday_periods.csv.

{{ config(severity='warn') }}

select max(clean.travel_date) as last_trip, max(holidays.last_day) as holiday_list_ends
from {{ ref('int_bookings_clean') }} as clean
cross join (select max(last_day) as last_day from {{ ref('holiday_periods') }}) as holidays
having max(clean.travel_date) > max(holidays.last_day)
