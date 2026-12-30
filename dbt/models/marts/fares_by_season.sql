-- Rafiq's third figure: how fares move with the seasons, by travel date. One row
-- for each holiday, and one for the other days of each month (ADR-017).
--
-- The average fare also moves when people fly to different places. So each fare is
-- compared with the usual one: the average on normal days for the same route and
-- cabin.

with bookings as (
    select
        clean.booking_date,
        clean.travel_date,
        clean.origin_code,
        clean.destination_code,
        clean.cabin,
        clean.fare,
        holidays.holiday,
        holidays.first_day as holiday_first_day,
        holidays.last_day as holiday_last_day
    from {{ ref('int_bookings_clean') }} as clean
    left join {{ ref('holiday_periods') }} as holidays
        on clean.travel_date between holidays.first_day and holidays.last_day
    where clean.is_counted_in_combined
),

usual as (
    select origin_code, destination_code, cabin, avg(fare) as usual_fare
    from bookings
    where travel_date is not null and holiday is null and fare is not null
    group by 1, 2, 3
),

placed as (
    select
        coalesce(bookings.holiday, to_char(bookings.travel_date, 'FMMonth YYYY'), 'Unknown') as period,
        bookings.holiday is not null as is_holiday,
        coalesce(bookings.holiday_first_day, date_trunc('month', bookings.travel_date)::date) as first_day,
        coalesce(
            bookings.holiday_last_day,
            (date_trunc('month', bookings.travel_date) + interval '1 month - 1 day')::date
        ) as last_day,
        bookings.fare,
        -- Empty when the route or cabin is unknown, so the fare cannot be compared.
        case when bookings.fare is not null then usual.usual_fare end as usual_fare
    from bookings
    left join usual using (origin_code, destination_code, cabin)
),

-- The booking days our files cover.
received as (
    select min(booking_date) as first_booking_date, max(booking_date) as last_booking_date
    from bookings
)

select
    placed.period,
    placed.is_holiday,
    placed.first_day,
    placed.last_day,
    count(*) as bookings,
    count(placed.fare) as bookings_with_fare,
    coalesce(sum(placed.fare), 0) as total_fare,
    round(avg(placed.fare), 2) as average_fare,

    case when placed.first_day is not null then
        round(100 * (sum(placed.fare) filter (where placed.usual_fare is not null)
                     / sum(placed.usual_fare) - 1), 1)
    end as difference_from_usual_pct,
    count(placed.usual_fare) as bookings_compared,

    -- People book up to 120 days ahead (ADR-004). A period is complete when our
    -- files cover all of that time, up to its last day.
    coalesce(
        placed.first_day - 120 >= received.first_booking_date
            and placed.last_day <= received.last_booking_date,
        false
    ) as is_complete
from placed
cross join received
group by
    placed.period, placed.is_holiday, placed.first_day, placed.last_day,
    received.first_booking_date, received.last_booking_date
