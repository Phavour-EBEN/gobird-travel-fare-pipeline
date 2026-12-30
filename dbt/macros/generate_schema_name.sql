{# Use the schema a model asks for, exactly as written. Without this, dbt joins
   it to the default one, and "mart" would become "staging_mart".
   The rehearsal target keeps the final figures apart from Rafiq's (ADR-018). #}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- set schema = (custom_schema_name or target.schema) | trim -%}
    {{ 'mart_rehearsal' if schema == 'mart' and target.name == 'rehearsal' else schema }}
{%- endmacro %}
