-- Incremental LMS load driven by ingested_at.
-- Run source/02_lms_changes.sql first, then this file.

\set ON_ERROR_STOP on
\pset pager off

BEGIN;

\i sql/etl/10_staging.sql

CREATE TABLE IF NOT EXISTS int.int_lms_events_incremental (LIKE int.int_lms_events_clean INCLUDING ALL);
TRUNCATE TABLE int.int_lms_events_incremental;

-- Preserve the before-watermark so the evidence can show it.
DROP TABLE IF EXISTS pg_temp.etl_incremental_state;
CREATE TEMP TABLE etl_incremental_state AS
SELECT
    coalesce(
        max(ingested_at),
        coalesce((SELECT max(watermark) FROM audit.load_watermark WHERE source_name = 'lms_events'),
                 timestamp '1900-01-01')
    ) AS watermark_before
FROM mart.fct_lms_event;

INSERT INTO audit.load_runs (
    load_type, load_date, watermark_before, source_rows, loaded_rows,
    rejected_rows, duplicate_rows, inserted_rows, updated_rows, audit_balanced
)
SELECT 'INCREMENTAL',
       DATE '2026-05-16',
       watermark_before,
       0, 0, 0, 0, 0, 0, false
FROM etl_incremental_state
RETURNING load_id \gset

WITH candidate AS (
    SELECT e.*,
           row_number() OVER (
               PARTITION BY event_id
               ORDER BY ingested_at DESC NULLS LAST
           ) AS rn
    FROM src.lms_events e
    CROSS JOIN etl_incremental_state s
    WHERE to_timestamp(btrim(e.ingested_at), 'YYYY-MM-DD HH24:MI:SS') > s.watermark_before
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
    FROM candidate
    WHERE rn = 1
),
conformed AS (
    SELECT p.*,
           s.student_key,
           d.date_key,
           d.term_key,
           CASE WHEN p.normalized_event_type = 'LOGIN' THEN -1 ELSE c.course_key END AS resolved_course_key,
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
    LEFT JOIN shared.dim_date d ON d.full_date = p.parsed_event_ts::date
    LEFT JOIN shared.dim_course c ON c.course_code = p.normalized_course_code
)
INSERT INTO int.int_lms_events_incremental (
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
           THEN CASE WHEN c.parsed_event_ts > COALESCE(c.parsed_due_ts, a.due_ts) THEN 1 ELSE 0 END
       END,
       CASE
           WHEN c.normalized_event_type = 'SUBMIT'
           THEN GREATEST(0, round(
               extract(epoch FROM (c.parsed_event_ts - COALESCE(c.parsed_due_ts, a.due_ts))) / 3600,
               2
           )::numeric(8,2))
       END
FROM conformed c
LEFT JOIN int.int_lms_assignments a
  ON a.assignment_id = NULLIF(btrim(c.assignment_id), '')
WHERE c.normalized_event_type IN ('LOGIN', 'VIEW', 'SUBMIT')
  AND c.parsed_event_ts IS NOT NULL
  AND c.parsed_event_ts::date <= DATE '2026-05-16'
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

-- Record rejects from new source rows.
WITH candidate AS (
    SELECT e.*,
           row_number() OVER (PARTITION BY event_id ORDER BY ingested_at DESC NULLS LAST) AS rn
    FROM src.lms_events e
    CROSS JOIN etl_incremental_state s
    WHERE to_timestamp(btrim(e.ingested_at), 'YYYY-MM-DD HH24:MI:SS') > s.watermark_before
),
parsed AS (
    SELECT *,
           upper(btrim(event_type)) AS normalized_event_type,
           upper(btrim(student_id)) AS normalized_student_id,
           CASE
               WHEN event_ts LIKE '%/%'
               THEN to_timestamp(btrim(event_ts), 'MM/DD/YYYY HH24:MI:SS')
               ELSE to_timestamp(btrim(event_ts), 'YYYY-MM-DD HH24:MI:SS')
           END AS parsed_event_ts
    FROM candidate
    WHERE rn = 1
)
INSERT INTO rej.rej_lms_events (load_id, event_id, reason, source_row)
SELECT (SELECT max(load_id) FROM audit.load_runs),
       event_id,
       CASE
           WHEN normalized_event_type IS NULL
             OR normalized_event_type NOT IN ('LOGIN', 'VIEW', 'SUBMIT') THEN 'unknown_event_type'
           WHEN parsed_event_ts IS NULL THEN 'invalid_event_timestamp'
           WHEN parsed_event_ts::date > DATE '2026-05-16' THEN 'future_event'
           WHEN NOT EXISTS (
               SELECT 1 FROM shared.dim_student s
               WHERE s.student_id = normalized_student_id
                 AND parsed_event_ts::date >= s.valid_from
                 AND parsed_event_ts::date < s.valid_to
           ) THEN 'unknown_student'
           ELSE 'invalid_incremental_row'
       END,
       row_to_json(parsed)::text
FROM parsed
WHERE normalized_event_type IS NULL
   OR normalized_event_type NOT IN ('LOGIN', 'VIEW', 'SUBMIT')
   OR parsed_event_ts IS NULL
   OR parsed_event_ts::date > DATE '2026-05-16'
   OR NOT EXISTS (
       SELECT 1 FROM shared.dim_student s
       WHERE s.student_id = normalized_student_id
         AND parsed_event_ts::date >= s.valid_from
         AND parsed_event_ts::date < s.valid_to
   );

-- Count inserts and updates before applying CDC.
DROP TABLE IF EXISTS pg_temp.etl_incremental_counts;
CREATE TEMP TABLE etl_incremental_counts AS
SELECT
    count(*) FILTER (
        WHERE NOT EXISTS (
            SELECT 1 FROM mart.fct_lms_event f
            WHERE f.event_id = i.event_id
        )
    ) AS inserted_rows,
    count(*) FILTER (
        WHERE EXISTS (
            SELECT 1 FROM mart.fct_lms_event f
            WHERE f.event_id = i.event_id
        )
    ) AS updated_rows
FROM int.int_lms_events_incremental i;

-- Updates first, then inserts.
UPDATE mart.fct_lms_event f
SET date_key = i.date_key,
    term_key = i.term_key,
    student_key = i.student_key,
    course_key = i.course_key,
    event_type_key = i.event_type_key,
    hour_of_day = i.hour_of_day,
    assignment_id = i.assignment_id,
    event_count = 1,
    is_late = i.is_late,
    hours_late = i.hours_late,
    event_ts = i.event_ts,
    due_ts = i.due_ts,
    ingested_at = i.ingested_at,
    loaded_at = now()
FROM int.int_lms_events_incremental i
WHERE f.event_id = i.event_id;

INSERT INTO mart.fct_lms_event (
    date_key, term_key, student_key, course_key, event_type_key,
    hour_of_day, event_id, assignment_id, event_count, is_late,
    hours_late, event_ts, due_ts, ingested_at
)
SELECT i.date_key, i.term_key, i.student_key, i.course_key, i.event_type_key,
       i.hour_of_day, i.event_id, i.assignment_id, 1, i.is_late,
       i.hours_late, i.event_ts, i.due_ts, i.ingested_at
FROM int.int_lms_events_incremental i
WHERE NOT EXISTS (
    SELECT 1 FROM mart.fct_lms_event f WHERE f.event_id = i.event_id
);

WITH latest AS (
    SELECT max(load_id) AS load_id FROM audit.load_runs
),
candidate AS (
    SELECT e.*,
           row_number() OVER (PARTITION BY event_id ORDER BY ingested_at DESC NULLS LAST) AS rn
    FROM src.lms_events e
    CROSS JOIN etl_incremental_state s
    WHERE to_timestamp(btrim(e.ingested_at), 'YYYY-MM-DD HH24:MI:SS') > s.watermark_before
),
totals AS (
    SELECT
        (SELECT count(*) FROM candidate) AS source_rows,
        (SELECT count(*) FROM mart.fct_lms_event) AS loaded_rows,
        (SELECT count(*) FROM rej.rej_lms_events r
         WHERE r.load_id = (SELECT load_id FROM latest)) AS rejected_rows,
        ((SELECT count(*) FROM candidate)
         - (SELECT count(DISTINCT event_id) FROM candidate)) AS duplicate_rows,
        (SELECT inserted_rows FROM etl_incremental_counts) AS inserted_rows,
        (SELECT updated_rows FROM etl_incremental_counts) AS updated_rows,
        -- An empty batch (for example, running this file a second time) keeps the old watermark,
        -- so the run is recorded with 0 rows instead of failing on a NULL watermark.
        coalesce((SELECT max(ingested_at) FROM int.int_lms_events_incremental),
                 (SELECT watermark_before FROM etl_incremental_state)) AS watermark_after
)
UPDATE audit.load_runs l
SET source_rows = t.source_rows,
    loaded_rows = t.inserted_rows + t.updated_rows,
    rejected_rows = t.rejected_rows,
    duplicate_rows = t.duplicate_rows,
    inserted_rows = t.inserted_rows,
    updated_rows = t.updated_rows,
    watermark_after = t.watermark_after,
    audit_balanced =
        t.source_rows = t.inserted_rows + t.updated_rows
                       + t.rejected_rows + t.duplicate_rows
FROM totals t
WHERE l.load_id = (SELECT load_id FROM latest);

INSERT INTO audit.load_watermark (source_name, watermark)
VALUES (
    'lms_events',
    (SELECT watermark_after FROM audit.load_runs
     WHERE load_id = (SELECT max(load_id) FROM audit.load_runs))
)
ON CONFLICT (source_name) DO UPDATE
SET watermark = EXCLUDED.watermark;

\echo 'Incremental-load audit'
SELECT load_id, source_rows, inserted_rows, updated_rows,
       rejected_rows, duplicate_rows,
       source_rows - inserted_rows - updated_rows - rejected_rows - duplicate_rows AS difference,
       audit_balanced
FROM audit.load_runs
WHERE load_id = (SELECT max(load_id) FROM audit.load_runs);

COMMIT;
