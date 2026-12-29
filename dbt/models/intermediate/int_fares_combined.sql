-- Both suppliers' rows in one table, with airlines and cities matched to one
-- agreed name (ADR-008). Still one row for every row received: repeated
-- bookings are dealt with in the next model.

{# Named one by one, so a column can never be stacked under the wrong one. #}
{% set columns = [
    'supplier', 'booking_id', 'booking_dates', 'travel_dates', 'return_dates',
    'airline_code', 'origin_printed', 'destination_printed', 'cabin', 'passengers',
    'base_fare', 'taxes', 'fees', 'printed_total', 'currency', 'channel',
    'delivery_id', 'file_name', 'line_number', 'loaded_at',
] | join(', ') %}

with combined as (
    select {{ columns }} from {{ ref('stg_fares_consolidator_a') }}
    union all
    select {{ columns }} from {{ ref('stg_fares_consolidator_b') }}
),

-- A supplier may write a city's name or its airport code.
known_names as (
    select {{ tidy_name('written_as') }} as name, airport_code from {{ ref('city_names') }}
    union
    select {{ tidy_name('airport_code') }}, airport_code from {{ ref('airports') }}
)

select
    combined.*,
    airlines.airline_name,
    origin.airport_code as origin_code,
    destination.airport_code as destination_code,

    -- Written, but not in our lists. An empty city is a gap, not an unknown name.
    combined.airline_code is not null and airlines.airline_code is null as has_unknown_airline,
    (combined.origin_printed is not null and origin.airport_code is null)
        or (combined.destination_printed is not null and destination.airport_code is null)
        as has_unknown_city
from combined
left join {{ ref('airlines') }} as airlines
    on airlines.airline_code = combined.airline_code
left join known_names as origin
    on origin.name = {{ tidy_name('combined.origin_printed') }}
left join known_names as destination
    on destination.name = {{ tidy_name('combined.destination_printed') }}
