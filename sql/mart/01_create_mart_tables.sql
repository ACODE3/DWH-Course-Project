-- TEDW Course Project · Project Group 5 · LMS activity mart
-- Mart tables, designed by the Data Architect (see docs/architecture/03_dimensional_model.md).
--
-- Safe to run again: it creates only what is missing and never deletes data.
-- Run it after the shared dimensions are loaded, from the repo folder:
--   psql -d tedw -f sql/mart/01_create_mart_tables.sql
--
-- No indexes are added here on purpose, apart from the primary and unique keys.
-- The Performance Tuner records the "before" plan on this plain table, then adds an index or a partition.

\set ON_ERROR_STOP on
SET client_min_messages = warning;

BEGIN;
CREATE SCHEMA IF NOT EXISTS mart;

-- ---------------------------------------------------------------------------
-- Our own dimension: the three kinds of LMS event. A fixed lookup (SCD Type 1).
-- There is no -1 row: an event with an unknown type is rejected, never loaded.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS mart.dim_event_type (
    event_type_key   smallint PRIMARY KEY,          -- surrogate key made by the warehouse
    event_type_code  text     NOT NULL UNIQUE,      -- LOGIN, VIEW, SUBMIT (after cleaning: trimmed, upper case)
    event_type_name  text     NOT NULL,
    is_course_event  boolean  NOT NULL,             -- false for LOGIN: a login belongs to no course
    has_deadline     boolean  NOT NULL              -- true for SUBMIT: is_late and hours_late apply
);

INSERT INTO mart.dim_event_type (event_type_key, event_type_code, event_type_name, is_course_event, has_deadline)
VALUES (1, 'LOGIN',  'Login',      false, false),
       (2, 'VIEW',   'Page view',  true,  false),
       (3, 'SUBMIT', 'Submission', true,  true)
ON CONFLICT (event_type_key) DO NOTHING;

-- ---------------------------------------------------------------------------
-- Fact: one row per LMS event (a transaction fact).
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS mart.fct_lms_event (
    event_key       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,  -- surrogate key of the fact row

    -- Dimension keys. Every key must exist in its dimension.
    date_key        integer  NOT NULL REFERENCES shared.dim_date (date_key),        -- date of event_ts, e.g. 20260317
    term_key        integer  NOT NULL REFERENCES shared.dim_term (term_key),        -- from shared.dim_date.term_key of that date
    student_key     integer  NOT NULL REFERENCES shared.dim_student (student_key),  -- the student's row valid on that date (SCD Type 2)
    course_key      integer  NOT NULL REFERENCES shared.dim_course (course_key),    -- -1 for a LOGIN
    event_type_key  smallint NOT NULL REFERENCES mart.dim_event_type (event_type_key),
    hour_of_day     smallint NOT NULL CHECK (hour_of_day BETWEEN 0 AND 23),         -- 0 to 23, from event_ts

    -- Degenerate dimensions: source ids kept on the row, with no table of their own.
    event_id        text     NOT NULL UNIQUE,       -- the LMS id; UNIQUE enforces the grain and stops duplicates
    assignment_id   text,                           -- SUBMIT only

    -- Measures
    event_count     smallint NOT NULL DEFAULT 1 CHECK (event_count = 1),
    is_late         smallint CHECK (is_late IN (0, 1)),          -- SUBMIT only: 1 when event_ts is after due_ts
    hours_late      numeric(8,2) CHECK (hours_late >= 0),        -- SUBMIT only: hours after the deadline, 0 when on time

    -- Times and audit columns
    event_ts        timestamp NOT NULL,             -- when it happened (cleaned to one format)
    due_ts          timestamp,                      -- SUBMIT only: the deadline
    ingested_at     timestamp NOT NULL,             -- when it reached the LMS database; the incremental load's watermark
    loaded_at       timestamptz NOT NULL DEFAULT now(),

    -- The date and hour must come from the event time.
    CONSTRAINT date_key_matches_event_ts CHECK (
        date_key = (extract(year FROM event_ts) * 10000
                  + extract(month FROM event_ts) * 100
                  + extract(day FROM event_ts))::integer),
    CONSTRAINT hour_matches_event_ts CHECK (hour_of_day = extract(hour FROM event_ts)::smallint),

    -- A submission has an assignment, a deadline and both late measures. Other events have none of them.
    CONSTRAINT submit_columns_together CHECK (
        (assignment_id IS NULL     AND due_ts IS NULL     AND is_late IS NULL     AND hours_late IS NULL)
     OR (assignment_id IS NOT NULL AND due_ts IS NOT NULL AND is_late IS NOT NULL AND hours_late IS NOT NULL))
);

COMMIT;

\echo 'Mart tables ready. Row counts:'
SELECT 'mart.dim_event_type' AS mart_table, count(*) AS row_count FROM mart.dim_event_type
UNION ALL SELECT 'mart.fct_lms_event', count(*) FROM mart.fct_lms_event;
