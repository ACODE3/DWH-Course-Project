-- Detect source/staging schema drift before and after a source upgrade.

\set ON_ERROR_STOP on
\pset pager off

\echo 'LMS event source columns versus staging'
SELECT s.ordinal_position AS source_position,
       s.column_name AS source_column,
       t.ordinal_position AS staging_position,
       t.column_name AS staging_column
FROM (
    SELECT ordinal_position, column_name
    FROM information_schema.columns
    WHERE table_schema = 'src' AND table_name = 'lms_events'
) s
FULL OUTER JOIN (
    SELECT ordinal_position, column_name
    FROM information_schema.columns
    WHERE table_schema = 'stg' AND table_name = 'stg_lms_events'
) t USING (column_name)
ORDER BY coalesce(s.ordinal_position, 999), coalesce(t.ordinal_position, 999);

\echo 'LMS assignment source columns versus staging'
SELECT s.ordinal_position AS source_position,
       s.column_name AS source_column,
       t.ordinal_position AS staging_position,
       t.column_name AS staging_column
FROM (
    SELECT ordinal_position, column_name
    FROM information_schema.columns
    WHERE table_schema = 'src' AND table_name = 'lms_assignments'
) s
FULL OUTER JOIN (
    SELECT ordinal_position, column_name
    FROM information_schema.columns
    WHERE table_schema = 'stg' AND table_name = 'stg_lms_assignments'
) t USING (column_name)
ORDER BY coalesce(s.ordinal_position, 999), coalesce(t.ordinal_position, 999);
