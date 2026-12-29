-- Warns about each airline or city that is not in our lists, and how many rows
-- use it. The rows are still counted, as "Unknown", until someone adds the name
-- to seeds/city_names.csv, airports.csv or airlines.csv (ADR-008, ADR-010).

{{ config(severity='warn') }}

with known_names as (
    select {{ tidy_name('written_as') }} as name from {{ ref('city_names') }}
    union
    select {{ tidy_name('airport_code') }} from {{ ref('airports') }}
)

select 'airline' as kind, airline_code as written, supplier, count(*) as row_count
from {{ ref('int_fares_combined') }}
where has_unknown_airline
group by 2, 3

union all

select 'city', city.written, supplier, count(*)
from {{ ref('int_fares_combined') }}
cross join lateral (values (origin_printed), (destination_printed)) as city (written)
where has_unknown_city
  and {{ tidy_name('city.written') }} not in (select name from known_names)
group by 2, 3
