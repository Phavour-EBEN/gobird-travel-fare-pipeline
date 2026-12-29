{# Use the schema a model asks for, exactly as written. Without this, dbt joins
   it to the default one, and "mart" would become "staging_mart". #}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {{ (custom_schema_name or target.schema) | trim }}
{%- endmacro %}
