-- TEDW Course Project · Project Group 5 · LMS activity mart
-- Governed semantic metric: LMS event count.
-- Run after the shared dimensions and mart fact table are loaded:
--   psql -d tedw -f sql/analyst/02_governed_metric.sql

\set ON_ERROR_STOP on
\pset pager off

CREATE OR REPLACE VIEW mart.v_lms_event_count WITH (security_invoker = true) AS
SELECT
    f.event_key,
    d.full_date,
    d.year_month,
    d.day_name,
    d.is_exam_week,
    f.hour_of_day,
    s.student_id,
    s.full_name,
    p.program_code,
    col.college_code,
    c.course_code,
    c.course_title,
    et.event_type_code,
    f.event_count,
    f.is_late,
    f.hours_late
FROM mart.fct_lms_event f
JOIN shared.dim_date d
  ON d.date_key = f.date_key
JOIN shared.dim_student s
  ON s.student_key = f.student_key
JOIN shared.dim_program p
  ON p.program_key = s.program_key
JOIN shared.dim_college col
  ON col.college_key = p.college_key
JOIN shared.dim_course c
  ON c.course_key = f.course_key
JOIN mart.dim_event_type et
  ON et.event_type_key = f.event_type_key;

\echo 'Governed metric view ready: mart.v_lms_event_count'
