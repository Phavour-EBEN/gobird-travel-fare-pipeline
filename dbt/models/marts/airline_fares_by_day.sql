-- Fares for each airline on each booking day: how many, and what they add up to.
-- One row per booking date and airline.
--
-- It stores totals and counts, not averages, because averages cannot be combined.
-- One fare of 100,000 on Monday and nine of 50,000 on Tuesday average 55,000, not
-- 75,000. With totals and counts, any period can be worked out correctly.
--
-- Each run works out every day again but saves only the rows that changed, so a
-- late file or a corrected booking updates its own day, however old (ADR-015).

{{ config(
    materialized='incremental',
    incremental_strategy='delete+insert',
    unique_key='day_airline',
    on_schema_change='fail',
    post_hook="delete from {{ this }} where bookings + a_bookings + b_bookings = 0"
) }}

{% set figures = [
    'bookings', 'bookings_with_fare', 'total_fare',
    'a_bookings', 'a_bookings_with_fare', 'a_total_fare',
    'b_bookings', 'b_bookings_with_fare', 'b_total_fare',
] %}
{% set columns = ['day_airline', 'booking_date', 'airline_code', 'airline_name'] + figures %}

with by_day as (
    select
        -- A key that is never empty, even for a booking without a settled date.
        coalesce(booking_date::text, 'no date') || ' ' || airline_code as day_airline,
        booking_date,
        airline_code,
        coalesce(airline_name, 'Unknown') as airline_name,

        -- Both suppliers together. A booking that both sent counts once (ADR-003).
        count(*) filter (where is_counted_in_combined) as bookings,
        count(fare) filter (where is_counted_in_combined) as bookings_with_fare,
        coalesce(sum(fare) filter (where is_counted_in_combined), 0) as total_fare,

        -- Each supplier on its own, with all of its bookings and its own fares.
        count(*) filter (where supplier = 'consolidator_a') as a_bookings,
        count(fare) filter (where supplier = 'consolidator_a') as a_bookings_with_fare,
        coalesce(sum(fare) filter (where supplier = 'consolidator_a'), 0) as a_total_fare,

        count(*) filter (where supplier = 'consolidator_b') as b_bookings,
        count(fare) filter (where supplier = 'consolidator_b') as b_bookings_with_fare,
        coalesce(sum(fare) filter (where supplier = 'consolidator_b'), 0) as b_total_fare
    from {{ ref('int_bookings_clean') }}
    group by 1, 2, 3, 4
)

{% if is_incremental() %}

, changed as (
    select {{ columns | join(', ') }} from by_day
    except
    select {{ columns | join(', ') }} from {{ this }}
),

-- Rows with no bookings left, such as when a corrected booking moves to another
-- day. They are saved as zeros, and the post_hook then removes them.
emptied as (
    select
        day_airline, booking_date, airline_code, airline_name
        {%- for figure in figures %}, 0 as {{ figure }}{% endfor %}
    from {{ this }} as saved
    where not exists (select 1 from by_day where by_day.day_airline = saved.day_airline)
)

select {{ columns | join(', ') }}, now() as updated_at from changed
union all
select {{ columns | join(', ') }}, now() as updated_at from emptied

{% else %}

select {{ columns | join(', ') }}, now() as updated_at from by_day

{% endif %}
