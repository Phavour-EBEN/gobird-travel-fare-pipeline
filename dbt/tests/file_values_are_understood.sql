-- Stops the figures when more than 5% of the values in one column of a file cannot
-- be understood, such as dates written in a new way. The supplier has probably
-- changed its file. Fewer than 3 such values only give a warning, unless they are
-- all that the file has in that column (ADR-024).
-- What to do: runbooks/file-layout-changed.md.

select
    supplier, file_name, delivery_id, column_name, example,
    not_understood || ' of ' || written_values as not_understood
from {{ ref('int_file_readability') }}
where is_too_many
