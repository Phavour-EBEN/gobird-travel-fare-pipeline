-- Settles the dates that could be read two ways, using only evidence in the
-- files (ADR-004). A date the evidence cannot settle stays empty, never guessed.
-- One row per supplier and booking ID.
--
-- "materialized" makes PostgreSQL work out a step once. Without it, each step is
-- repeated inside the later ones, and the model takes about four times longer.

{# Suppliers whose booking IDs rise with the booking date (checked in F-03). #}
{% set ids_in_booking_order = "('consolidator_a')" %}

with clear_dates as (
    select
        supplier, booking_id, booking_dates, travel_dates, return_dates,
        case when cardinality(booking_dates) = 1 then booking_dates[1] end as clear_date
    from {{ ref('int_bookings') }}
),

-- When could this booking have been made? Between the clear dates of its
-- neighbours by ID or, where IDs are only roughly in order, within a week of the
-- clear dates of the 20 bookings on each side. The file a booking came in is not
-- used: an hourly file can be too small to hold a single clear date.
limits as (
    select
        *,
        case when supplier in {{ ids_in_booking_order }}
            then max(clear_date) over (partition by supplier order by booking_id)
            else min(clear_date) over nearby - 7
        end as earliest,
        case when supplier in {{ ids_in_booking_order }}
            then min(clear_date) over (partition by supplier order by booking_id desc)
            else max(clear_date) over nearby + 7
        end as latest
    from clear_dates
    window nearby as (
        partition by supplier
        order by length(booking_id), booking_id  -- so that FA-100000 comes after FA-99999
        rows between 20 preceding and 20 following
    )
),

booked as materialized (
    select
        limits.*,
        case
            when clear_date is not null then clear_date
            when cardinality(within_limits) = 1 then within_limits[1]
            when cardinality(before_travel) = 1 then before_travel[1]
        end as booking_date
    from limits
    cross join lateral (
        select
            array(select d from unnest(booking_dates) as d
                  where d between coalesce(earliest, d) and coalesce(latest, d)) as within_limits,
            array(select d from unnest(booking_dates) as d
                  where exists (select 1 from unnest(travel_dates) as t
                                where t - d between 1 and 120)) as before_travel
    ) as readings
),

-- Travel is 1 to 120 days after booking...
after_booking as materialized (
    select
        *,
        case when booking_date is null then travel_dates
             else array(select t from unnest(travel_dates) as t where t - booking_date between 1 and 120)
        end as travel_after_booking
    from booked
),

-- ...and a trip lasts 3 to 30 days.
trip_length as materialized (
    select
        *,
        array(select t from unnest(travel_after_booking) as t
              where exists (select 1 from unnest(return_dates) as r
                            where r - t between 3 and 30)) as travel_with_usual_stay
    from after_booking
),

travelled as materialized (
    select
        *,
        case
            when travel_dates is null then 'not_given'
            when cardinality(travel_dates) = 0 then 'unreadable'
            when cardinality(travel_dates) = 1 then 'only_one_reading'
            when cardinality(travel_after_booking) = 1 then 'days_after_booking'
            when cardinality(travel_with_usual_stay) = 1 then 'length_of_trip'
            else 'undecided'
        end as travel_date_settled_by
    from trip_length
),

settled as materialized (
    select
        *,
        case travel_date_settled_by
            when 'only_one_reading' then travel_dates[1]
            when 'days_after_booking' then travel_after_booking[1]
            when 'length_of_trip' then travel_with_usual_stay[1]
        end as travel_date
    from travelled
),

returned as (
    select
        settled.*,
        -- Such as the default date of 1 June 2025 (ADR-009).
        coalesce((select max(r) from unnest(return_dates) as r)
                 < coalesce(travel_date, (select min(t) from unnest(travel_dates) as t), booking_date),
                 false) as has_return_before_departure,
        array(select r from unnest(return_dates) as r
              where r - travel_date between 3 and 30) as return_with_usual_stay
    from settled
)

select
    supplier,
    booking_id,
    booking_date,
    travel_date,
    travel_date_settled_by,
    case
        when has_return_before_departure then null
        when cardinality(return_dates) = 1 then return_dates[1]
        when cardinality(return_with_usual_stay) = 1 then return_with_usual_stay[1]
    end as return_date,
    return_dates is null as has_no_return,
    has_return_before_departure
from returned
