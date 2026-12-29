{# Keep only the letters, in small case, so DHAKA, " Dhaka" and dhaka are one name. #}
{% macro tidy_name(column) -%}
    regexp_replace(lower({{ column }}), '[^a-z]', '', 'g')
{%- endmacro %}
