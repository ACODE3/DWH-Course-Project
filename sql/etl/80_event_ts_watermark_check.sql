-- LMS deep dive (checklist 4.4): how many late events would a watermark on event_ts have missed?
-- Run it after source/02_lms_changes.sql and sql/etl/40_incremental_load.sql, from the repository folder:
--   psql -w -U postgres -h localhost -d tedw -f sql/etl/80_event_ts_watermark_check.sql
-- It only reads.
--
-- Both watermarks come from the data, not from a typed-in time:
--   ingested_at watermark = watermark_before of the first INCREMENTAL run in audit.load_runs
--                           (the newest ingested_at of the first load, saved before file 02 was loaded).
--   event_ts watermark    = the newest event_ts among the fact rows that were already loaded then
--                           (ingested_at <= the ingested_at watermark).
-- The event_ts watermark comes from the cleaned fact, so the events dated in the future
-- (clock errors, rejected in the first load) cannot push it forward.
--
-- A late event arrived after the first load (ingested_at > ingested_at watermark) but happened
-- before the newest event of the first load (event_ts <= event_ts watermark). A load that only reads
-- rows with event_ts after the event_ts watermark never sees it.

\set ON_ERROR_STOP on
\pset pager off

DROP TABLE IF EXISTS pg_temp.lms_watermarks;
CREATE TEMP TABLE lms_watermarks AS
WITH first_incremental AS (
    SELECT watermark_before AS ingested_at_watermark
    FROM audit.load_runs
    WHERE load_type = 'INCREMENTAL'
    ORDER BY load_id
    LIMIT 1
)
SELECT i.ingested_at_watermark,
       (SELECT max(f.event_ts)
        FROM mart.fct_lms_event f
        WHERE f.ingested_at <= i.ingested_at_watermark) AS event_ts_watermark
FROM first_incremental i;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_temp.lms_watermarks) THEN
        RAISE EXCEPTION 'No INCREMENTAL load in audit.load_runs yet. Run source/02_lms_changes.sql and sql/etl/40_incremental_load.sql first.';
    END IF;
END $$;

\echo 'The two watermarks, as they were before file 02 was loaded'
SELECT ingested_at_watermark, event_ts_watermark
FROM lms_watermarks;

\echo 'Source rows of file 02: all copies, and distinct events'
WITH new_source AS (
    SELECT e.event_id,
           CASE
               WHEN e.event_ts LIKE '%/%'
               THEN to_timestamp(btrim(e.event_ts), 'MM/DD/YYYY HH24:MI:SS')
               ELSE to_timestamp(btrim(e.event_ts), 'YYYY-MM-DD HH24:MI:SS')
           END::timestamp AS parsed_event_ts
    FROM src.lms_events e
    CROSS JOIN lms_watermarks w
    WHERE to_timestamp(btrim(e.ingested_at), 'YYYY-MM-DD HH24:MI:SS')::timestamp > w.ingested_at_watermark
)
SELECT count(*)                                  AS source_rows_after_watermark,
       count(DISTINCT n.event_id)                AS distinct_events,
       count(DISTINCT n.event_id)
           FILTER (WHERE n.parsed_event_ts <= w.event_ts_watermark) AS distinct_late_events
FROM new_source n
CROSS JOIN lms_watermarks w;

\echo 'Loaded fact rows: picked up by the ingested_at watermark, and missed by an event_ts watermark'
SELECT count(*) FILTER (WHERE f.ingested_at > w.ingested_at_watermark)
           AS loaded_by_ingested_at_watermark,
       count(*) FILTER (WHERE f.ingested_at > w.ingested_at_watermark
                          AND f.event_ts <= w.event_ts_watermark)
           AS late_events_missed_by_event_ts_watermark
FROM mart.fct_lms_event f
CROSS JOIN lms_watermarks w;

\echo 'How late the late events arrived'
SELECT et.event_type_code,
       count(*)                         AS late_events,
       min(f.ingested_at - f.event_ts)  AS shortest_delay,
       max(f.ingested_at - f.event_ts)  AS longest_delay
FROM mart.fct_lms_event f
JOIN mart.dim_event_type et ON et.event_type_key = f.event_type_key
CROSS JOIN lms_watermarks w
WHERE f.ingested_at > w.ingested_at_watermark
  AND f.event_ts <= w.event_ts_watermark
GROUP BY et.event_type_code
ORDER BY et.event_type_code;

\echo 'Five sample late events (oldest first)'
SELECT f.event_id,
       f.event_ts,
       f.ingested_at,
       f.ingested_at - f.event_ts AS arrived_after
FROM mart.fct_lms_event f
CROSS JOIN lms_watermarks w
WHERE f.ingested_at > w.ingested_at_watermark
  AND f.event_ts <= w.event_ts_watermark
ORDER BY f.event_ts, f.event_id
LIMIT 5;
