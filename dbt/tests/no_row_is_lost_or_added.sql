-- Stops the build unless every row the suppliers sent is in int_fares_combined
-- exactly once.

with received as (
    select _delivery_id as delivery_id, _line_number as line_number
    from {{ source('raw', 'fares_consolidator_a') }}
    union all
    select _delivery_id, _line_number
    from {{ source('raw', 'fares_consolidator_b') }}
),

combined as (
    select delivery_id, line_number, count(*) as copies
    from {{ ref('int_fares_combined') }}
    group by 1, 2
)

select delivery_id, line_number, coalesce(combined.copies, 0) as copies
from received
full join combined using (delivery_id, line_number)
where combined.copies is distinct from 1 or received.delivery_id is null
