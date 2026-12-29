-- Each way a supplier writes a date must give the right possible dates.
-- Returns the examples that are read wrongly, so no rows means it works.
-- (dbt's own unit tests cannot compare lists of dates.)

with examples (meaning, written, expected) as (
    values
        ('year first',              '2026-05-06',   '{2026-05-06}'::date[]),
        ('no separators',           '20260506',     '{2026-05-06}'),
        ('month spelled out',       '06-May-2026',  '{2026-05-06}'),
        ('spaces around it',        ' 2026-05-06 ', '{2026-05-06}'),
        ('could be either',         '05/06/2026',   '{2026-05-06,2026-06-05}'),
        ('same either way',         '06/06/2026',   '{2026-06-06}'),
        ('only day first fits',     '25/06/2026',   '{2026-06-25}'),
        ('only month first fits',   '06/25/2026',   '{2026-06-25}'),
        ('dots are day first',      '05.06.26',     '{2026-06-05}'),
        ('not a real date',         '31/02/2026',   '{}'),
        ('all zeros',               '00/00/0000',   '{}'),
        ('not a date at all',       'N/A',          '{}'),
        ('a word PostgreSQL knows', 'today',        '{}'),
        ('blank',                   '',             null),
        ('missing',                 null,           null)
),

results as (
    select *, {{ possible_dates('written', day_first_separator='.') }} as actual
    from examples
)

select * from results where actual is distinct from expected

union all

-- The day-first separator differs by supplier.
select * from (
    select 'slashes day first', '05/06/2026', '{2026-06-05}'::date[],
           {{ possible_dates("'05/06/2026'", day_first_separator='/') }} as actual
) as slashes
where actual is distinct from '{2026-06-05}'::date[]
