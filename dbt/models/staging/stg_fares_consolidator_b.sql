-- Consolidator B's (FlyAsia) rows in the shape both suppliers share (ADR-011).
-- One row out for every row in. This only translates how B writes things:
-- repeated bookings, unclear dates and missing values are settled later, for
-- both suppliers together.

select
    'consolidator_b'::text as supplier,
    nullif(trim(ref), '') as booking_id,

    {{ possible_dates('txn_dt', day_first_separator='/') }} as booking_dates,
    {{ possible_dates('out_date', day_first_separator='/') }} as travel_dates,
    {{ possible_dates('in_date', day_first_separator='/') }} as return_dates,

    nullif(upper(regexp_replace(carrier, '\s', '', 'g')), '') as airline_code,
    nullif(trim("from"), '') as origin_printed,
    case when trim("to") not in ('', 'XXX', 'N/A') then trim("to") end as destination_printed,
    case trim(class_of_service)
        when 'Y' then 'Economy'
        when 'W' then 'Premium Economy'
        when 'J' then 'Business'
        when 'F' then 'First'
        else nullif(trim(class_of_service), '')  -- a new letter is kept, and a test warns about it
    end as cabin,
    case
        when lower(trim(pax)) = '1 adult' then 1
        when lower(trim(pax)) = 'two' then 2
        when trim(pax) ~ '^[1-9]\d?$' then pax::integer  -- 0 means not known
    end as passengers,

    nullif({{ read_amount('fare_amount') }}, 0) as base_fare,  -- B writes 0 when the fare is missing
    {{ read_amount('tax_amount') }} as taxes,
    {{ read_amount('fee_amount') }} as fees,
    {{ read_amount('grand_total') }} as printed_total,
    nullif(upper(trim(ccy)), '') as currency,

    null::text as channel,  -- B's "source" column only repeats its own name

    _delivery_id as delivery_id,
    _file_name as file_name,
    _line_number as line_number,
    _loaded_at as loaded_at
from {{ source('raw', 'fares_consolidator_b') }}
