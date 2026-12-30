-- Stops the build when a day belongs to two holidays, because its trips would be
-- counted twice, or when a holiday ends before it starts.

select a.holiday, a.first_day, a.last_day, b.holiday as overlaps_with
from {{ ref('holiday_periods') }} as a
left join {{ ref('holiday_periods') }} as b
    on a.holiday <> b.holiday
    and a.first_day <= b.last_day
    and b.first_day <= a.last_day
where b.holiday is not null or a.last_day < a.first_day
