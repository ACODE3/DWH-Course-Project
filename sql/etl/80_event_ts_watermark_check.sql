-- LMS deep dive: count change-batch events missed by an event_ts watermark.

\set ON_ERROR_STOP on
\pset pager off

CREATE TEMP TABLE lms_change_batch_import (
    event_id text,
    student_id text,
    course_code text,
    event_type text,
    event_ts text,
    assignment_id text,
    due_ts text,
    ingested_at text
);

\copy lms_change_batch_import FROM 'source/csv/lms_events_changes.csv' WITH (FORMAT csv, HEADER true)

WITH state AS (
    SELECT watermark_before AS ingested_watermark_before
    FROM audit.load_runs
    WHERE load_type = 'INCREMENTAL'
    ORDER BY load_id DESC
    LIMIT 1
),
base_watermark AS (
    SELECT timestamp '2026-05-09 18:00:15' AS event_ts_watermark
),
change_events AS (
    SELECT e.*,
           CASE
               WHEN e.event_ts LIKE '%/%'
               THEN to_timestamp(btrim(e.event_ts), 'MM/DD/YYYY HH24:MI:SS')
               ELSE to_timestamp(btrim(e.event_ts), 'YYYY-MM-DD HH24:MI:SS')
           END AS parsed_event_ts,
           to_timestamp(btrim(e.ingested_at), 'YYYY-MM-DD HH24:MI:SS') AS parsed_ingested_at
    FROM lms_change_batch_import e
),
missed AS (
    SELECT c.*
    FROM change_events c
    CROSS JOIN base_watermark w
    WHERE c.parsed_ingested_at > w.event_ts_watermark
      AND c.parsed_event_ts <= w.event_ts_watermark
)
SELECT
    (SELECT count(*) FROM missed) AS late_events_missed_by_event_ts_watermark,
    (SELECT count(*) FROM change_events) AS change_rows_loaded_by_ingested_at;
