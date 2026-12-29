-- Stops the build unless every supplier booking is in int_bookings_clean exactly
-- once, and only bookings we chose to leave out have no fare.

with clean as (
    select
        supplier,
        booking_id,
        count(*) as copies,
        bool_or((fare is null) <> (fare_source in ('left_out_not_taka', 'left_out_negative', 'no_price')))
            as fare_does_not_fit_its_source
    from {{ ref('int_bookings_clean') }}
    group by 1, 2
)

select supplier, booking_id, clean.copies, clean.fare_does_not_fit_its_source
from {{ ref('int_bookings') }} as bookings
full join clean using (supplier, booking_id)
where clean.copies is distinct from 1
   or bookings.booking_id is null
   or clean.fare_does_not_fit_its_source
