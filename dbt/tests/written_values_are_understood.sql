-- Warns when a supplier wrote a date, a number of passengers or an amount that we
-- could not understand, such as "three" passengers or 31/02/2026. Without this, the
-- value would quietly become empty. Airlines, cities, cabins and currencies have
-- their own warnings. Many in one file stop the figures: file_values_are_understood.

{{ config(severity='warn') }}

select supplier, file_name, line_number, column_name, written
from {{ ref('int_written_values') }}
where not is_understood
  and column_name not in ('airline', 'from', 'to', 'cabin', 'currency')
