{# Safe ways to turn a supplier's text into a value. Text that cannot be read
   becomes empty instead of stopping the build. #}


{# An amount such as 10284.01, "BDT 4,500.00" or 6,911/- #}
{% macro read_amount(column) -%}
    (select case when digits ~ '^-?\d+(\.\d+)?$' then digits::numeric end
     from regexp_replace({{ column }}, 'BDT|,|/-|\s', '', 'g') as digits)
{%- endmacro %}


{# One reading of a date, day first or month first. Dates that start with the
   year or spell out the month read the same either way. #}
{% macro read_date(text, first) -%}
    (select case when iso ~ '^\d{4}-\d\d-\d\d$|^\d{8}$|^\d\d-[A-Z][a-z]{2}-\d{4}$'
                  and pg_input_is_valid(iso, 'date') then iso::date end
     from (select case
               -- cut 05/06/2026 up by position: regexp_replace took several times longer
               when {{ text }} ~ '^\d\d[/.-]\d\d[/.-](20)?\d\d$'
                   then '20' || right({{ text }}, 2)
                        || '-' || substr({{ text }}, {{ 4 if first == 'day' else 1 }}, 2)
                        || '-' || substr({{ text }}, {{ 1 if first == 'day' else 4 }}, 2)
               else {{ text }}
           end as iso) as rearranged)
{%- endmacro %}


{# Every date the text could mean (ADR-004):
     null          nothing was written
     {}            something was written, but it is not a real date
     {one date}    only one reading is possible
     {two dates}   it could be either, and a later model decides
   day_first_separator: the separator this supplier uses only for day-first dates. #}
{% macro possible_dates(column, day_first_separator) -%}
    (select case
        when coalesce(written, '') = '' then null
        when substr(written, 3, 1) = '{{ day_first_separator }}' and day_first is not null
            then array[day_first]
        else array(select distinct d from unnest(array[day_first, month_first]) as d
                   where d is not null order by d)
     end
     from (select written,
                  {{ read_date('written', 'day') }} as day_first,
                  {{ read_date('written', 'month') }} as month_first
           from trim({{ column }}) as written) as readings)
{%- endmacro %}
