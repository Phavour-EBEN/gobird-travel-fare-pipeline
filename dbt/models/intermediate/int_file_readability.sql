-- How many values in each column of each file we could not understand (ADR-024).
-- One row per file and column.

with counted as (
    select
        supplier, file_name, delivery_id, column_name,
        count(*) as written_values,
        count(*) filter (where not is_understood) as not_understood,
        min(written) filter (where not is_understood) as example
    from {{ ref('int_written_values') }}
    group by 1, 2, 3, 4
)

select
    *,
    round(100.0 * not_understood / written_values, 2) as percent_not_understood,
    -- One or two odd values in a small file are only a warning, unless they are
    -- all that the file has in this column.
    not_understood > written_values * {{ var('not_understood_limit') }}
        and (not_understood >= 3 or not_understood = written_values) as is_too_many
from counted
