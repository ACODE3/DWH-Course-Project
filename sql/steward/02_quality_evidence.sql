\set ON_ERROR_STOP on
\pset pager off

\echo 'Source-to-staging counts'
SELECT 'lms_events' AS source_table,
       (SELECT count(*) FROM src.lms_events) AS source_rows,
       (SELECT count(*) FROM stg.stg_lms_events) AS staging_rows,
       (SELECT count(*) FROM src.lms_events) =
       (SELECT count(*) FROM stg.stg_lms_events) AS counts_match
UNION ALL
SELECT 'lms_assignments',
       (SELECT count(*) FROM src.lms_assignments),
       (SELECT count(*) FROM stg.stg_lms_assignments),
       (SELECT count(*) FROM src.lms_assignments) =
       (SELECT count(*) FROM stg.stg_lms_assignments);

\echo 'Cleaning rules: rows affected by normalization or deduplication'
SELECT 'event_type trimmed and uppercased' AS rule_name,
       count(*) FILTER (
           WHERE event_type IS DISTINCT FROM upper(btrim(event_type))
       ) AS rows_touched
FROM stg.stg_lms_events
UNION ALL
SELECT 'student_id trimmed and uppercased',
       count(*) FILTER (
           WHERE student_id IS DISTINCT FROM upper(btrim(student_id))
       )
FROM stg.stg_lms_events
UNION ALL
SELECT 'course_code trimmed and uppercased',
       count(*) FILTER (
           WHERE course_code IS DISTINCT FROM upper(btrim(course_code))
       )
FROM stg.stg_lms_events
UNION ALL
SELECT 'alternate event timestamp format parsed',
       count(*) FILTER (WHERE event_ts LIKE '%/%')
FROM stg.stg_lms_events
UNION ALL
SELECT 'duplicate event deliveries removed',
       count(*) - count(DISTINCT event_id)
FROM stg.stg_lms_events;

\echo 'Rejects by reason'
SELECT reason, count(*) AS rejected_rows
FROM rej.rej_lms_events
GROUP BY reason
ORDER BY reason;

\echo 'Three rejected-row examples'
SELECT event_id, reason, left(source_row, 200) AS source_row_sample
FROM rej.rej_lms_events
ORDER BY reject_id
LIMIT 3;

\echo 'Load audit reconciliation'
SELECT load_id, load_type, source_rows, loaded_rows, rejected_rows, duplicate_rows,
       source_rows - loaded_rows - rejected_rows - duplicate_rows AS difference,
       audit_balanced
FROM audit.load_runs
ORDER BY load_id;

\echo 'Latest full-load quality tests'
SELECT load_id, test_name, test_type, problem_rows, result
FROM audit.test_results
WHERE load_id = (
    SELECT max(load_id)
    FROM audit.load_runs
    WHERE load_type = 'FULL'
)
ORDER BY test_id;

\echo 'Latest incremental quality tests'
SELECT load_id, test_name, test_type, problem_rows, result
FROM audit.test_results
WHERE load_id = (
    SELECT max(load_id)
    FROM audit.load_runs
    WHERE load_type = 'INCREMENTAL'
)
ORDER BY test_id;

\echo 'Latest incremental watermark and counts'
SELECT load_id, watermark_before, watermark_after, source_rows,
       inserted_rows, updated_rows, rejected_rows, duplicate_rows,
       audit_balanced
FROM audit.load_runs
WHERE load_type = 'INCREMENTAL'
ORDER BY load_id DESC
LIMIT 1;
