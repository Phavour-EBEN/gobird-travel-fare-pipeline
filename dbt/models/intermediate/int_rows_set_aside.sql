-- Every row that is not counted, why, and which row was kept instead.

with compared as (
    select
        aside.supplier,
        aside.booking_id,
        aside.delivery_id,
        aside.file_name,
        aside.line_number,
        kept.delivery_id as kept_delivery_id,
        kept.line_number as kept_line_number,
        difference.*
    from {{ ref('int_booking_rows') }} as aside
    join {{ ref('int_booking_rows') }} as kept
        on kept.supplier = aside.supplier
        and kept.booking_id = aside.booking_id
        and kept.version_rank = 1
    cross join lateral (
        select
            coalesce(bool_or(kept.details ? name and aside.details ? name), false) as has_conflict,
            coalesce(bool_or(not kept.details ? name), false) as knows_more,
            string_agg(
                format('%s: %s, kept %s', name,
                       coalesce(aside.details ->> name, 'nothing'), coalesce(kept.details ->> name, 'nothing')),
                '; ' order by name
            ) as differences
        from jsonb_object_keys(kept.details || aside.details) as name
        where kept.details -> name is distinct from aside.details -> name
    ) as difference
    where aside.version_rank > 1
)

select
    supplier,
    booking_id,
    delivery_id,
    file_name,
    line_number,
    kept_delivery_id,
    kept_line_number,
    case
        when delivery_id <> kept_delivery_id then 'newer_file_received'
        when differences is null then 'exact_copy'
        when knows_more then 'each_has_something_missing'
        when has_conflict then 'conflicting_values'
        else 'less_complete'
    end as reason,
    differences
from compared
