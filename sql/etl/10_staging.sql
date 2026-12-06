-- LMS ETL staging
-- Copy the source tables unchanged into the staging schema.

\set ON_ERROR_STOP on
\pset pager off

CREATE SCHEMA IF NOT EXISTS stg;
CREATE SCHEMA IF NOT EXISTS int;
CREATE SCHEMA IF NOT EXISTS rej;
CREATE SCHEMA IF NOT EXISTS audit;

CREATE TABLE IF NOT EXISTS stg.stg_lms_events (
    event_id text,
    student_id text,
    course_code text,
    event_type text,
    event_ts text,
    assignment_id text,
    due_ts text,
    ingested_at text
);

CREATE TABLE IF NOT EXISTS stg.stg_lms_assignments (
    assignment_id text,
    course_code text,
    academic_term text,
    title text,
    due_ts text
);

TRUNCATE TABLE stg.stg_lms_events;
TRUNCATE TABLE stg.stg_lms_assignments;

INSERT INTO stg.stg_lms_events
SELECT event_id, student_id, course_code, event_type, event_ts,
       assignment_id, due_ts, ingested_at
FROM src.lms_events;

INSERT INTO stg.stg_lms_assignments
SELECT assignment_id, course_code, academic_term, title, due_ts
FROM src.lms_assignments;

CREATE TABLE IF NOT EXISTS int.int_lms_assignments (
    assignment_id text PRIMARY KEY,
    course_code text,
    academic_term text,
    title text,
    due_ts timestamp
);

TRUNCATE TABLE int.int_lms_assignments;

INSERT INTO int.int_lms_assignments
SELECT btrim(assignment_id),
       upper(btrim(course_code)),
       btrim(academic_term),
       btrim(title),
       CASE
           WHEN due_ts IS NULL OR btrim(due_ts) = '' THEN NULL
           ELSE to_timestamp(due_ts, 'YYYY-MM-DD HH24:MI:SS')
       END
FROM stg.stg_lms_assignments
WHERE assignment_id IS NOT NULL;
