-- Record unrecoverable/full-load rows for the latest load.

\set ON_ERROR_STOP on

INSERT INTO rej.rej_lms_events (
    load_id, event_id, reason, source_row
)
WITH source_dedup AS (
    SELECT e.*
    FROM stg.stg_lms_events e
),
parsed AS (
    SELECT *,
           upper(btrim(event_type)) AS normalized_event_type,
           upper(btrim(student_id)) AS normalized_student_id,
           upper(btrim(course_code)) AS normalized_course_code,
           CASE
               WHEN event_ts LIKE '%/%'
               THEN to_timestamp(btrim(event_ts), 'MM/DD/YYYY HH24:MI:SS')
               ELSE to_timestamp(btrim(event_ts), 'YYYY-MM-DD HH24:MI:SS')
           END AS parsed_event_ts
    FROM source_dedup
)
SELECT (SELECT max(load_id) FROM audit.load_runs),
       event_id,
       reason,
       row_to_json(parsed)::text
FROM parsed
CROSS JOIN LATERAL (
    SELECT
        CASE
            WHEN normalized_event_type IS NULL
              OR normalized_event_type NOT IN ('LOGIN', 'VIEW', 'SUBMIT')
                THEN 'unknown_event_type'
            WHEN parsed_event_ts IS NULL
                THEN 'invalid_event_timestamp'
            WHEN parsed_event_ts::date > DATE '2026-05-10'
                THEN 'future_event'
            WHEN NOT EXISTS (
                SELECT 1
                FROM shared.dim_student s
                WHERE s.student_id = normalized_student_id
                  AND parsed_event_ts::date >= s.valid_from
                  AND parsed_event_ts::date < s.valid_to
            ) THEN 'unknown_student'
            WHEN normalized_event_type <> 'LOGIN'
             AND NOT EXISTS (
                 SELECT 1 FROM shared.dim_course c
                 WHERE c.course_code = normalized_course_code
             ) THEN 'unknown_course'
            WHEN normalized_event_type = 'SUBMIT'
             AND (
                 NULLIF(btrim(assignment_id), '') IS NULL
                 OR (
                     due_ts IS NULL OR btrim(due_ts) = ''
                 ) AND NOT EXISTS (
                     SELECT 1 FROM int.int_lms_assignments a
                     WHERE a.assignment_id = NULLIF(btrim(parsed.assignment_id), '')
                 )
             ) THEN 'invalid_submission'
            ELSE NULL
        END AS reason
) r
WHERE reason IS NOT NULL;
