\set ON_ERROR_STOP on
\pset pager off

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM audit.load_runs
        WHERE load_type = 'INCREMENTAL'
    ) THEN
        RAISE EXCEPTION 'No incremental load exists to test.';
    END IF;
END;
$$;

WITH latest AS (
    SELECT load_id, load_date, watermark_after
    FROM audit.load_runs
    WHERE load_type = 'INCREMENTAL'
    ORDER BY load_id DESC
    LIMIT 1
),
checks AS (
    SELECT l.load_id,
           'Fact keys exist'::text AS test_name,
           'completeness'::text AS test_type,
           (
               SELECT count(*)
               FROM mart.fct_lms_event f
               LEFT JOIN shared.dim_date d ON d.date_key = f.date_key
               LEFT JOIN shared.dim_term t ON t.term_key = f.term_key
               LEFT JOIN shared.dim_student s ON s.student_key = f.student_key
               LEFT JOIN shared.dim_course c ON c.course_key = f.course_key
               LEFT JOIN mart.dim_event_type e ON e.event_type_key = f.event_type_key
               WHERE d.date_key IS NULL OR t.term_key IS NULL
                  OR s.student_key IS NULL OR c.course_key IS NULL
                  OR e.event_type_key IS NULL
           ) AS problem_rows
    FROM latest l

    UNION ALL

    SELECT l.load_id,
           'Event dates and submission measures are valid',
           'validity',
           (
               SELECT count(*)
               FROM mart.fct_lms_event f
               JOIN mart.dim_event_type e USING (event_type_key)
               WHERE f.event_ts::date > l.load_date
                  OR (
                      e.event_type_code = 'SUBMIT'
                      AND (
                          f.assignment_id IS NULL
                          OR f.due_ts IS NULL
                          OR f.is_late IS NULL
                          OR f.hours_late IS NULL
                          OR f.is_late <> CASE WHEN f.event_ts > f.due_ts THEN 1 ELSE 0 END
                          OR f.hours_late <> GREATEST(
                              0,
                              round(
                                  extract(epoch FROM (f.event_ts - f.due_ts)) / 3600,
                                  2
                              )::numeric(8,2)
                          )
                      )
                  )
                  OR (
                      e.event_type_code <> 'SUBMIT'
                      AND (
                          f.assignment_id IS NOT NULL
                          OR f.due_ts IS NOT NULL
                          OR f.is_late IS NOT NULL
                          OR f.hours_late IS NOT NULL
                      )
                  )
           )
    FROM latest l

    UNION ALL

    SELECT l.load_id,
           'One fact row per event_id',
           'uniqueness',
           (
               SELECT count(*) - count(DISTINCT event_id)
               FROM mart.fct_lms_event
           )
    FROM latest l

    UNION ALL

    SELECT l.load_id,
           'Incremental watermark is within two days of load date',
           'freshness',
           CASE
               WHEN l.watermark_after IS NULL
                 OR l.watermark_after::date NOT BETWEEN l.load_date - 2 AND l.load_date + 2
               THEN 1
               ELSE 0
           END
    FROM latest l
)
INSERT INTO audit.test_results (load_id, test_name, test_type, problem_rows, result)
SELECT load_id, test_name, test_type, problem_rows,
       CASE WHEN problem_rows = 0 THEN 'PASS' ELSE 'FAIL' END
FROM checks;

SELECT load_id, test_name, test_type, problem_rows, result
FROM audit.test_results
WHERE load_id = (
    SELECT max(load_id)
    FROM audit.load_runs
    WHERE load_type = 'INCREMENTAL'
)
ORDER BY test_id;
