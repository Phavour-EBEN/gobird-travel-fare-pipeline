-- Every supplier booking with its gaps filled and one fare to use. The final
-- figures are all built from this table. One row per supplier and booking ID.
--
-- A gap is filled only when the files prove the value (ADR-007). Everything else
-- stays empty, and every filled value is flagged.

with filled as (
    select
        bookings.*,
        coalesce(bookings.base_fare, bookings.printed_total - bookings.taxes - bookings.fees) as filled_base_fare,
        -- A's row for the same booking, when there is one (ADR-003).
        coalesce(bookings.destination_code, a_booking.destination_code) as filled_destination_code,
        coalesce(bookings.cabin, a_booking.cabin) as filled_cabin
    from {{ ref('int_bookings') }} as bookings
    left join {{ ref('int_booking_matches') }} as matches
        on bookings.supplier = 'consolidator_b'
        and matches.b_booking_id = bookings.booking_id
        and matches.is_linked
    left join {{ ref('int_bookings') }} as a_booking
        on a_booking.supplier = 'consolidator_a'
        and a_booking.booking_id = matches.a_booking_id
),

added_up as (
    select *, filled_base_fare + taxes + fees as parts_total
    from filled
),

-- The same fare rule for every supplier. The first line that fits is used.
priced as (
    select
        *,
        case
            when currency is distinct from 'BDT' then 'left_out_not_taka'                -- ADR-005
            when coalesce(printed_total, parts_total) < 0 then 'left_out_negative'       -- ADR-005
            when printed_total is null and parts_total is null then 'no_price'           -- ADR-007
            when printed_total is null then 'parts_total_was_blank'                      -- ADR-007
            when abs(printed_total - parts_total) > 2 then 'parts_total_disagreed'       -- ADR-006
            else 'printed_total'
        end as fare_source
    from added_up
)

select
    priced.supplier,
    priced.booking_id,

    -- False only for B's half of a pair, which combined figures count through A's row.
    counted.booking_id is not null as is_counted_in_combined,
    counted.matching_b_booking_id,

    priced.airline_code,
    priced.airline_name,
    priced.origin_code,
    priced.filled_destination_code as destination_code,
    dates.booking_date,
    dates.travel_date,
    dates.return_date,
    priced.filled_cabin as cabin,
    priced.passengers,
    priced.channel,

    priced.currency,
    priced.filled_base_fare as base_fare,
    priced.taxes,
    priced.fees,
    priced.printed_total,
    priced.fare_source,
    case
        when priced.fare_source = 'printed_total' then priced.printed_total
        when priced.fare_source in ('parts_total_was_blank', 'parts_total_disagreed') then priced.parts_total
    end as fare,

    priced.base_fare is null and priced.filled_base_fare is not null as is_base_fare_filled,
    priced.destination_code is null and priced.filled_destination_code is not null as is_destination_filled,
    priced.cabin is null and priced.filled_cabin is not null as is_cabin_filled,

    priced.delivery_id,
    priced.file_name,
    priced.line_number,
    priced.loaded_at
from priced
inner join {{ ref('int_booking_dates') }} as dates using (supplier, booking_id)
left join {{ ref('int_bookings_counted_once') }} as counted using (supplier, booking_id)
