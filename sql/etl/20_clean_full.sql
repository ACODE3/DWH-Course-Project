-- LMS full-load cleaning and reject handling

\set ON_ERROR_STOP on
\pset pager off

CREATE TABLE IF NOT EXISTS rej.rej_lms_events (
    reject_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    load_id bigint,
    event_id text,
    reason text NOT NULL,
    source_row text,
    rejected_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS int.int_lms_events_clean (
    event_id text PRIMARY KEY,
    student_id text NOT NULL,
    course_code text,
    event_type text NOT NULL,
    event_ts timestamp NOT NULL,
    assignment_id text,
    due_ts timestamp,
    ingested_at timestamp NOT NULL,
    student_key integer NOT NULL,
    date_key integer NOT NULL,
    term_key integer NOT NULL,
    course_key integer NOT NULL,
    event_type_key smallint NOT NULL,
    hour_of_day smallint NOT NULL,
    is_late smallint,
    hours_late numeric(8,2)
);

CREATE TABLE IF NOT EXISTS audit.load_runs (
    load_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    load_type text NOT NULL,
    load_date date NOT NULL,
    watermark_before timestamp,
    watermark_after timestamp,
    source_rows bigint NOT NULL,
    loaded_rows bigint NOT NULL,
    rejected_rows bigint NOT NULL,
    duplicate_rows bigint NOT NULL,
    inserted_rows bigint NOT NULL DEFAULT 0,
    updated_rows bigint NOT NULL DEFAULT 0,
    audit_balanced boolean NOT NULL,
    ran_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS audit.load_watermark (
    source_name text PRIMARY KEY,
    watermark timestamp NOT NULL
);

CREATE TABLE IF NOT EXISTS audit.test_results (
    test_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    load_id bigint,
    test_name text NOT NULL,
    test_type text NOT NULL,
    problem_rows bigint NOT NULL,
    result text NOT NULL DEFAULT 'FAIL',
    ran_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE audit.test_results
    DROP CONSTRAINT IF EXISTS test_results_result_check;

ALTER TABLE audit.test_results
    ADD CONSTRAINT test_results_result_check CHECK (result IN ('PASS', 'FAIL'));

-- Record this load so rejects and audits are traceable.
INSERT INTO audit.load_runs (
    load_type, load_date, source_rows, loaded_rows, rejected_rows,
    duplicate_rows, audit_balanced
)
VALUES (
    'FULL', DATE '2026-05-10', 0, 0, 0, 0, false
)
RETURNING load_id \gset

TRUNCATE TABLE int.int_lms_events_clean;

WITH source_dedup AS (
    SELECT e.*,
           row_number() OVER (
               PARTITION BY event_id
               ORDER BY ingested_at DESC NULLS LAST
           ) AS rn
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
           END AS parsed_event_ts,
           CASE
               WHEN due_ts IS NULL OR btrim(due_ts) = '' THEN NULL
               ELSE to_timestamp(btrim(due_ts), 'YYYY-MM-DD HH24:MI:SS')
           END AS parsed_due_ts,
           to_timestamp(btrim(ingested_at), 'YYYY-MM-DD HH24:MI:SS') AS parsed_ingested_at
    FROM source_dedup
    WHERE rn = 1
),
conformed AS (
    SELECT p.*,
           s.student_key,
           d.date_key,
           d.term_key,
           CASE
               WHEN p.normalized_event_type = 'LOGIN' THEN -1
               ELSE c.course_key
           END AS resolved_course_key,
           CASE p.normalized_event_type
               WHEN 'LOGIN' THEN 1
               WHEN 'VIEW' THEN 2
               WHEN 'SUBMIT' THEN 3
           END AS resolved_event_type_key
    FROM parsed p
    LEFT JOIN shared.dim_student s
      ON s.student_id = p.normalized_student_id
     AND p.parsed_event_ts::date >= s.valid_from
     AND p.parsed_event_ts::date < s.valid_to
    LEFT JOIN shared.dim_date d
      ON d.full_date = p.parsed_event_ts::date
    LEFT JOIN shared.dim_course c
      ON c.course_code = p.normalized_course_code
)
INSERT INTO int.int_lms_events_clean (
    event_id, student_id, course_code, event_type, event_ts,
    assignment_id, due_ts, ingested_at, student_key, date_key,
    term_key, course_key, event_type_key, hour_of_day, is_late, hours_late
)
SELECT c.event_id,
       c.normalized_student_id,
       c.normalized_course_code,
       c.normalized_event_type,
       c.parsed_event_ts,
       NULLIF(btrim(c.assignment_id), ''),
       COALESCE(c.parsed_due_ts, a.due_ts),
       c.parsed_ingested_at,
       c.student_key,
       c.date_key,
       c.term_key,
       c.resolved_course_key,
       c.resolved_event_type_key,
       extract(hour FROM c.parsed_event_ts)::smallint,
       CASE
           WHEN c.normalized_event_type = 'SUBMIT'
            AND COALESCE(c.parsed_due_ts, a.due_ts) IS NOT NULL
           THEN CASE WHEN c.parsed_event_ts > COALESCE(c.parsed_due_ts, a.due_ts) THEN 1 ELSE 0 END
       END,
       CASE
           WHEN c.normalized_event_type = 'SUBMIT'
            AND COALESCE(c.parsed_due_ts, a.due_ts) IS NOT NULL
           THEN GREATEST(
                   0,
                   round(
                       extract(epoch FROM (c.parsed_event_ts - COALESCE(c.parsed_due_ts, a.due_ts))) / 3600,
                       2
                   )::numeric(8,2)
                )
       END
FROM conformed c
LEFT JOIN int.int_lms_assignments a
  ON a.assignment_id = NULLIF(btrim(c.assignment_id), '')
WHERE c.normalized_event_type IN ('LOGIN', 'VIEW', 'SUBMIT')
  AND c.parsed_event_ts IS NOT NULL
  AND c.parsed_event_ts::date <= DATE '2026-05-10'
  AND c.student_key IS NOT NULL
  AND c.date_key IS NOT NULL
  AND c.term_key IS NOT NULL
  AND (
      c.normalized_event_type = 'LOGIN'
      OR c.resolved_course_key IS NOT NULL
  )
  AND (
      c.normalized_event_type <> 'SUBMIT'
      OR (
          NULLIF(btrim(c.assignment_id), '') IS NOT NULL
          AND COALESCE(c.parsed_due_ts, a.due_ts) IS NOT NULL
      )
  );
