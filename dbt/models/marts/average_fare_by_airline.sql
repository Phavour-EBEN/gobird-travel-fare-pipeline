-- Rafiq's first figure: the average fare for each airline, from both suppliers
-- together and from each one on its own. One row per airline.

select
    airline_code,
    airline_name,

    round(sum(total_fare) / nullif(sum(bookings_with_fare), 0), 2) as average_fare,
    sum(bookings)::bigint as bookings,
    sum(bookings_with_fare)::bigint as bookings_with_fare,

    round(sum(a_total_fare) / nullif(sum(a_bookings_with_fare), 0), 2) as a_average_fare,
    sum(a_bookings_with_fare)::bigint as a_bookings_with_fare,

    round(sum(b_total_fare) / nullif(sum(b_bookings_with_fare), 0), 2) as b_average_fare,
    sum(b_bookings_with_fare)::bigint as b_bookings_with_fare,

    min(booking_date) as first_booking_date,
    max(booking_date) as last_booking_date
from {{ ref('airline_fares_by_day') }}
group by 1, 2
