-- CSELEC1C Course Project (TEDW). Practice data made for this course, not real records.
\set ON_ERROR_STOP on
SET client_min_messages = warning;
-- LMS activity: the office's source system, schema src. Every column is text.
-- Running this file again resets this office's source tables.
--   psql -d tedw -f source/01_lms_source.sql
-- This source is large, so the rows are in source/csv/lms_events.csv and this file loads them with \copy.
-- Run it from inside the pack folder (the folder that holds source/), in a terminal, not inside psql.

BEGIN;
CREATE SCHEMA IF NOT EXISTS src;
DROP TABLE IF EXISTS src.lms_events CASCADE;
DROP TABLE IF EXISTS src.lms_assignments CASCADE;

CREATE TABLE src.lms_events (
    event_id text,
    student_id text,
    course_code text,
    event_type text,
    event_ts text,
    assignment_id text,
    due_ts text,
    ingested_at text
);
CREATE TABLE src.lms_assignments (
    assignment_id text,
    course_code text,
    academic_term text,
    title text,
    due_ts text
);
\copy src.lms_events FROM 'source/csv/lms_events.csv' WITH (FORMAT csv, HEADER true)
\copy src.lms_assignments FROM 'source/csv/lms_assignments.csv' WITH (FORMAT csv, HEADER true)
COMMIT;

\echo 'Source loaded. Row counts:'
SELECT 'src.lms_events' AS source_table, count(*) AS row_count FROM src.lms_events
UNION ALL SELECT 'src.lms_assignments', count(*) FROM src.lms_assignments;
