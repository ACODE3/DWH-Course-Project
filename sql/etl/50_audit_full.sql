-- Audit and test the latest full load.

\set ON_ERROR_STOP on
\pset pager off

WITH ids AS (
    SELECT (SELECT max(load_id) FROM audit.load_runs) AS load_id
),
values AS (
    SELECT
        i.load_id,
        (SELECT count(*) FROM stg.stg_lms_events) AS source_rows,
        (SELECT count(*) FROM mart.fct_lms_event) AS loaded_rows,
        (SELECT count(*) FROM rej.rej_lms_events r WHERE r.load_id = i.load_id) AS rejected_rows,
        (
            (SELECT count(*) FROM stg.stg_lms_events)
          - (SELECT count(DISTINCT event_id) FROM stg.stg_lms_events)
        ) AS duplicate_rows
    FROM ids i
)
UPDATE audit.load_runs l
SET
    load_date = DATE '2026-05-10',
    source_rows = v.source_rows,
    loaded_rows = v.loaded_rows,
    rejected_rows = v.rejected_rows,
    duplicate_rows = v.duplicate_rows,
    watermark_before = NULL,
    watermark_after = (
        SELECT max(ingested_at)
        FROM int.int_lms_events_clean
    ),
    audit_balanced =
        v.source_rows = v.loaded_rows + v.rejected_rows + v.duplicate_rows
FROM values v
WHERE l.load_id = v.load_id;

WITH latest AS (
    SELECT max(load_id) AS load_id FROM audit.load_runs
),
checks(test_name, test_type, problem_rows) AS (
    SELECT 'Fact keys exist',
           'completeness',
           count(*)
    FROM mart.fct_lms_event f
    LEFT JOIN shared.dim_date d ON d.date_key = f.date_key
    LEFT JOIN shared.dim_term t ON t.term_key = f.term_key
    LEFT JOIN shared.dim_student s ON s.student_key = f.student_key
    LEFT JOIN shared.dim_course c ON c.course_key = f.course_key
    LEFT JOIN mart.dim_event_type e ON e.event_type_key = f.event_type_key
    WHERE d.date_key IS NULL OR t.term_key IS NULL OR s.student_key IS NULL
       OR c.course_key IS NULL OR e.event_type_key IS NULL

    UNION ALL
    SELECT 'Event dates and submission fields are valid',
           'validity',
           count(*)
    FROM mart.fct_lms_event f
    JOIN mart.dim_event_type e USING (event_type_key)
    WHERE f.event_ts::date > DATE '2026-05-10'
       OR (e.event_type_code = 'SUBMIT') <> (f.is_late IS NOT NULL)

    UNION ALL
    SELECT 'One fact row per event_id',
           'uniqueness',
           count(*) - count(DISTINCT event_id)
    FROM mart.fct_lms_event

    UNION ALL
    SELECT 'Newest ingested event is within two days',
           'freshness',
           count(*)
    FROM (
        SELECT max(ingested_at) AS newest
        FROM mart.fct_lms_event
    ) x
    WHERE newest IS NULL
       OR newest::date < DATE '2026-05-08'
       OR newest::date > DATE '2026-05-12'
)
INSERT INTO audit.test_results (
    load_id, test_name, test_type, problem_rows, result
)
SELECT latest.load_id, c.test_name, c.test_type, c.problem_rows,
       CASE WHEN c.problem_rows = 0 THEN 'PASS' ELSE 'FAIL' END
FROM latest
CROSS JOIN checks c;

\echo 'Full-load audit'
SELECT load_id, load_type, source_rows, loaded_rows, rejected_rows,
       duplicate_rows, source_rows - loaded_rows - rejected_rows - duplicate_rows AS difference,
       audit_balanced
FROM audit.load_runs
WHERE load_id = (SELECT max(load_id) FROM audit.load_runs);

\echo 'Full-load tests'
SELECT test_name, test_type, problem_rows, result
FROM audit.test_results
WHERE load_id = (SELECT max(load_id) FROM audit.load_runs)
ORDER BY test_id;
