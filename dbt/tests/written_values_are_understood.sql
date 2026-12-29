-- Warns when a supplier wrote something that its translator could not read, such
-- as "three" passengers. Without this, the value would quietly become empty.
-- The known ways of writing "not given" are expected, so they are left out.

{{ config(severity='warn') }}

with compared as (
    select staged.supplier, staged.file_name, staged.line_number, value.*
    from {{ ref('stg_fares_consolidator_a') }} as staged
    join {{ source('raw', 'fares_consolidator_a') }} as written
        on written._delivery_id = staged.delivery_id and written._line_number = staged.line_number
    cross join lateral (
        values
            ('passengers', written.passengers, staged.passengers::numeric),
            ('base_fare', written.base_fare, staged.base_fare),
            ('printed_total', written.total_fare, staged.printed_total)
    ) as value (column_name, written, understood)

    union all

    select staged.supplier, staged.file_name, staged.line_number, value.*
    from {{ ref('stg_fares_consolidator_b') }} as staged
    join {{ source('raw', 'fares_consolidator_b') }} as written
        on written._delivery_id = staged.delivery_id and written._line_number = staged.line_number
    cross join lateral (
        values
            ('passengers', written.pax, staged.passengers::numeric),
            ('base_fare', written.fare_amount, staged.base_fare),
            ('printed_total', written.grand_total, staged.printed_total)
    ) as value (column_name, written, understood)
)

select *
from compared
where understood is null
  and trim(written) not in ('', 'TBA', 'BDT --')
  and trim(written) !~ '^(BDT)?\s*0(\.0+)?(/-)?$'  -- zero
