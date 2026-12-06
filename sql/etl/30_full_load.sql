-- Replace the mart fact with the cleaned full extract.

\set ON_ERROR_STOP on
\pset pager off

\i sql/mart/01_create_mart_tables.sql

BEGIN;

\i sql/etl/10_staging.sql
\i sql/etl/20_clean_full.sql
TRUNCATE TABLE rej.rej_lms_events;
\i sql/etl/21_reject_full.sql

TRUNCATE TABLE mart.fct_lms_event;

INSERT INTO mart.fct_lms_event (
    date_key, term_key, student_key, course_key, event_type_key,
    hour_of_day, event_id, assignment_id, event_count, is_late,
    hours_late, event_ts, due_ts, ingested_at
)
SELECT date_key, term_key, student_key, course_key, event_type_key,
       hour_of_day, event_id, assignment_id, 1, is_late,
       hours_late, event_ts, due_ts, ingested_at
FROM int.int_lms_events_clean;

\i sql/analyst/02_governed_metric.sql

\i sql/etl/50_audit_full.sql

COMMIT;
