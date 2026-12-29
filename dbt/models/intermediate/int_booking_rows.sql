-- Every row received, with its place among the rows for the same booking.
-- version_rank 1 is the row we count. The others are explained in
-- int_rows_set_aside.

with detailed as (
    select
        *,
        -- What this row tells us about the booking, leaving out what it does not know.
        jsonb_strip_nulls(jsonb_build_object(
            'booking_dates', nullif(booking_dates, '{}'),
            'travel_dates', nullif(travel_dates, '{}'),
            'return_dates', nullif(return_dates, '{}'),
            'airline_code', airline_code,
            'origin_code', origin_code,
            'destination_code', destination_code,
            'cabin', cabin,
            'passengers', passengers,
            'base_fare', base_fare,
            'taxes', taxes,
            'fees', fees,
            'printed_total', printed_total,
            'currency', currency
        )) as details
    from {{ ref('int_fares_combined') }}
)

select
    *,
    row_number() over (
        partition by supplier, booking_id
        order by
            delivery_id desc,                       -- the newest file wins (ADR-012)
            (destination_code is not null) desc,    -- then ADR-002: a known destination,
            (select count(*) from jsonb_object_keys(details)) desc,  -- the most details,
            line_number desc                        -- and the later line
    ) as version_rank
from detailed
