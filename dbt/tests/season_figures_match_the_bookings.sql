-- Stops the build unless fares_by_season adds up to the same bookings and fares
-- as int_bookings_clean, so no trip is lost or counted in two periods.

with bookings as (
    select count(*) as bookings, count(fare) as bookings_with_fare, coalesce(sum(fare), 0) as total_fare
    from {{ ref('int_bookings_clean') }}
    where is_counted_in_combined
),

seasons as (
    select
        coalesce(sum(bookings), 0) as bookings,
        coalesce(sum(bookings_with_fare), 0) as bookings_with_fare,
        coalesce(sum(total_fare), 0) as total_fare
    from {{ ref('fares_by_season') }}
)

select
    bookings.bookings, seasons.bookings as bookings_in_seasons,
    bookings.total_fare, seasons.total_fare as total_fare_in_seasons
from bookings, seasons
where (bookings.bookings, bookings.bookings_with_fare, bookings.total_fare)
    is distinct from (seasons.bookings, seasons.bookings_with_fare, seasons.total_fare)
