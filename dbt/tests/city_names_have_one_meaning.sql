-- Stops the build if a name in city_names.csv points at two airports, or has no
-- letters a to z to match on. The first would count bookings twice.

with known_names as (
    select {{ tidy_name('written_as') }} as name, airport_code from {{ ref('city_names') }}
    union
    select {{ tidy_name('airport_code') }}, airport_code from {{ ref('airports') }}
)

select name, count(*) as airports
from known_names
group by name
having count(*) > 1 or name = ''
