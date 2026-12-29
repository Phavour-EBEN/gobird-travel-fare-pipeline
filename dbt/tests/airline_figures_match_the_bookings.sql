-- Stops the build unless both airline tables add up to the same bookings and
-- fares as int_bookings_clean. A booking lost, or counted twice, shows up here.

with bookings as (
    select
        airline_code,
        count(*) filter (where is_counted_in_combined) as bookings,
        count(fare) filter (where is_counted_in_combined) as bookings_with_fare,
        round(avg(fare) filter (where is_counted_in_combined), 2) as average_fare,
        round(avg(fare) filter (where supplier = 'consolidator_a'), 2) as a_average_fare,
        round(avg(fare) filter (where supplier = 'consolidator_b'), 2) as b_average_fare
    from {{ ref('int_bookings_clean') }}
    group by 1
),

figures as (
    select airline_code, bookings, bookings_with_fare, average_fare, a_average_fare, b_average_fare
    from {{ ref('average_fare_by_airline') }}
),

different as (
    (select * from bookings except select * from figures)
    union all
    (select * from figures except select * from bookings)
)

select * from different
