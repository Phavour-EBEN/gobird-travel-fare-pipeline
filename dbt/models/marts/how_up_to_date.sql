-- How old the figures are, for whoever is about to use them (ADR-023).
-- One row per supplier.
--
-- A view, so the hours are worked out when it is opened. They stay right even
-- when the pipeline has been off for days.

{{ config(materialized='view') }}

with published as (
    select max(finished_at) as updated_at
    from {{ source('ops', 'finished_runs') }}
    where figures_published
),

files as (
    select supplier, max(received_at) as file_received_at
    from {{ source('raw', 'file_deliveries') }}
    where status = 'loaded'
    group by supplier
),

-- Read from a final table, because the tables before it are replaced during a run.
bookings as (
    select
        max(booking_date) filter (where a_bookings > 0) as a_last_booking,
        max(booking_date) filter (where b_bookings > 0) as b_last_booking
    from {{ ref('airline_fares_by_day') }}
),

ages as (
    select
        files.supplier,
        published.updated_at,
        files.file_received_at,
        case files.supplier
            when 'consolidator_a' then bookings.a_last_booking
            when 'consolidator_b' then bookings.b_last_booking
        end as last_booking_date,
        floor(extract(epoch from now() - published.updated_at) / 3600)::int as hours_since_update,
        floor(extract(epoch from now() - files.file_received_at) / 3600)::int as hours_since_last_file
    from files
    cross join published
    cross join bookings
)

select
    supplier,
    case
        when updated_at is null then 'The figures have never been updated'
        when hours_since_update >= 2
            then 'OLD: the figures were last updated ' || hours_since_update || ' hours ago'
        when hours_since_last_file >= {{ var('quiet_after_hours') }}
            then 'NO NEW FILE from this supplier for ' || hours_since_last_file || ' hours'
        else 'Up to date'
    end as status,
    updated_at at time zone 'Asia/Dhaka' as figures_updated_at,
    file_received_at at time zone 'Asia/Dhaka' as last_file_received_at,
    last_booking_date
from ages
