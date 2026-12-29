-- Consolidator A's rows in the shape both suppliers share (ADR-011).
-- One row out for every row in. This only translates how A writes things:
-- repeated bookings, unclear dates and city names are settled later, for both
-- suppliers together.

select
    'consolidator_a'::text as supplier,
    nullif(trim(booking_id), '') as booking_id,

    {{ possible_dates('booking_date', day_first_separator='.') }} as booking_dates,
    {{ possible_dates('depart_date', day_first_separator='.') }} as travel_dates,
    {{ possible_dates('return_date', day_first_separator='.') }} as return_dates,

    nullif(upper(regexp_replace(airline_code, '\s', '', 'g')), '') as airline_code,
    nullif(trim(origin_city), '') as origin_printed,
    nullif(trim(destination_city), '') as destination_printed,
    nullif(trim(cabin_class), '') as cabin,
    case
        when lower(trim(passengers)) = 'one' then 1
        when trim(passengers) ~ '^[1-9]\d?$' then passengers::integer  -- 0 means not known
    end as passengers,

    {{ read_amount('base_fare') }} as base_fare,
    {{ read_amount('taxes') }} as taxes,
    {{ read_amount('surcharges') }} as fees,
    {{ read_amount('total_fare') }} as printed_total,
    case
        when upper(trim(currency)) in ('USD', 'US$') then 'USD'
        else nullif(upper(trim(currency)), '')
    end as currency,

    nullif(trim(channel), '') as channel,

    _delivery_id as delivery_id,
    _file_name as file_name,
    _line_number as line_number,
    _loaded_at as loaded_at
from {{ source('raw', 'fares_consolidator_a') }}
