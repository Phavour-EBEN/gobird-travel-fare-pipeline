-- Every value a supplier wrote, and whether we could understand it (ADR-024).
-- One row per counted booking and column. A blank, or a known way of writing
-- "not given" such as TBA, is left out: there was nothing to understand.
--
-- Only rows we count are checked, so a corrected file clears the problem.

{{ config(materialized='view') }}

{# For each supplier: what we call the column, what they call it, and how we know it was understood. #}
{% set understood = {
    'booking date': 'cardinality(bookings.booking_dates) > 0',
    'travel date': 'cardinality(bookings.travel_dates) > 0',
    'return date': 'cardinality(bookings.return_dates) > 0',
    'airline': 'bookings.airline_name is not null',
    'from': 'bookings.origin_code is not null',
    'to': 'bookings.destination_code is not null',
    'cabin': "bookings.cabin in ('Economy', 'Premium Economy', 'Business', 'First')",
    'passengers': 'bookings.passengers is not null',
    'base fare': 'bookings.base_fare is not null',
    'taxes': 'bookings.taxes is not null',
    'fees': 'bookings.fees is not null',
    'total': 'bookings.printed_total is not null',
    'currency': "bookings.currency in ('BDT', 'USD')",
} %}
{% set written_in = {
    'consolidator_a': {
        'booking date': 'booking_date', 'travel date': 'depart_date', 'return date': 'return_date',
        'airline': 'airline_code', 'from': 'origin_city', 'to': 'destination_city',
        'cabin': 'cabin_class', 'passengers': 'passengers', 'base fare': 'base_fare',
        'taxes': 'taxes', 'fees': 'surcharges', 'total': 'total_fare', 'currency': 'currency',
    },
    'consolidator_b': {
        'booking date': 'txn_dt', 'travel date': 'out_date', 'return date': 'in_date',
        'airline': 'carrier', 'from': 'from', 'to': 'to',
        'cabin': 'class_of_service', 'passengers': 'pax', 'base fare': 'fare_amount',
        'taxes': 'tax_amount', 'fees': 'fee_amount', 'total': 'grand_total', 'currency': 'ccy',
    },
} %}

{% for supplier, columns in written_in.items() %}
select
    bookings.supplier,
    bookings.booking_id,
    bookings.delivery_id,
    bookings.file_name,
    bookings.line_number,
    value.column_name,
    trim(value.written) as written,
    coalesce(value.is_understood, false) as is_understood
from {{ ref('int_bookings') }} as bookings
inner join {{ source('raw', 'fares_' ~ supplier) }} as raw_row
    on raw_row._delivery_id = bookings.delivery_id and raw_row._line_number = bookings.line_number
cross join lateral (
    values
    {% for name, column in columns.items() %}
        ('{{ name }}', raw_row."{{ column }}", {{ understood[name] }}){{ ',' if not loop.last }}
    {% endfor %}
) as value (column_name, written, is_understood)
where bookings.supplier = '{{ supplier }}'
  and trim(value.written) not in ('', 'TBA', 'BDT --', 'XXX', 'N/A', '00/00/0000')
  and trim(value.written) !~ '^(BDT)?\s*0(\.0+)?(/-)?$'  -- zero
{{ 'union all' if not loop.last }}
{% endfor %}
