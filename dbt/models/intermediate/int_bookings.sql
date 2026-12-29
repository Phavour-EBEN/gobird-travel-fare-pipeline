-- One row per supplier and booking ID: the row we count (ADR-002, ADR-012).

{{ config(materialized='view') }}

select *
from {{ ref('int_booking_rows') }}
where version_rank = 1
