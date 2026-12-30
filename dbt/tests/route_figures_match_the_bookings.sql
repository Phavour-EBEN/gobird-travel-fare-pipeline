-- Stops the build unless popular_routes adds up to the same bookings as
-- int_bookings_clean, and each route's numbers agree with each other.

with bookings as (
    select
        count(*) filter (where is_counted_in_combined) as bookings,
        count(*) filter (where supplier = 'consolidator_a') as a_bookings,
        count(*) filter (where supplier = 'consolidator_b') as b_bookings
    from {{ ref('int_bookings_clean') }}
),

routes as (
    select
        coalesce(sum(bookings), 0) as bookings,
        coalesce(sum(a_bookings), 0) as a_bookings,
        coalesce(sum(b_bookings), 0) as b_bookings
    from {{ ref('popular_routes') }}
)

select 'the totals differ from the bookings' as problem, null as route
from bookings, routes
where (bookings.bookings, bookings.a_bookings, bookings.b_bookings)
    is distinct from (routes.bookings, routes.a_bookings, routes.b_bookings)

union all

select 'the suppliers do not add up to the bookings', route
from {{ ref('popular_routes') }}
where bookings <> a_bookings + b_bookings - bookings_sent_by_both
