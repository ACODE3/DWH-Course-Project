-- TEDW Course Project · Project Group 5 · LMS activity mart · Performance Tuner
-- Checklist 4.1 and 4.2: the plan of business question Q3, before and after tuning.
-- Q3: What is the late-submission rate of each course? Rank the courses within each college.
--
-- Run it from the repository folder:
--   psql -w -U postgres -h localhost -d tedw -f sql/tuner/01_q3_benchmark.sql
-- Run it 3 times in a row and record the 3rd run (warm cache), the same way as in Lecture 7.
--
-- Why the query filters on f.event_type_key = 3 and not on event_type_code = 'SUBMIT':
-- key 3 is fixed as SUBMIT in sql/mart/01_create_mart_tables.sql. When the filter goes through
-- the dim_event_type join, the planner cannot tell which key it gets, so it guesses about 158
-- submissions instead of about 15,000. It then picks nested loops that look up dim_college once
-- per row, and an index on the fact cannot help. With the filter on the fact's own column, the
-- planner uses the column statistics, estimates the rows well and can use the index.

\set ON_ERROR_STOP on
\pset pager off

-- Same settings as the Lecture 7 lab, so the plans are steady and easy to compare.
SET max_parallel_workers_per_gather = 0;
SET work_mem = '4MB';

\echo 'Event type key 3 (the filter used below)'
SELECT event_type_key, event_type_code
FROM mart.dim_event_type
WHERE event_type_key = 3;

\echo 'Indexes on mart.fct_lms_event right now'
SELECT indexname
FROM pg_indexes
WHERE schemaname = 'mart' AND tablename = 'fct_lms_event'
ORDER BY indexname;

\echo 'Q3 answer'
SELECT col.college_code,
       c.course_code,
       count(*)                                    AS submissions,
       sum(f.is_late)                              AS late_submissions,
       round(100.0 * sum(f.is_late) / count(*), 1) AS late_rate_pct,
       rank() OVER (PARTITION BY col.college_code
                    ORDER BY sum(f.is_late)::numeric / count(*) DESC, c.course_code) AS rank_in_college
FROM mart.fct_lms_event f
JOIN shared.dim_course   c   ON c.course_key    = f.course_key
JOIN shared.dim_college  col ON col.college_key = c.college_key
WHERE f.event_type_key = 3          -- 3 = SUBMIT
GROUP BY col.college_code, c.course_code
ORDER BY col.college_code, rank_in_college;

\echo 'Q3 plan'
EXPLAIN (ANALYZE, BUFFERS)
SELECT col.college_code,
       c.course_code,
       count(*)                                    AS submissions,
       sum(f.is_late)                              AS late_submissions,
       round(100.0 * sum(f.is_late) / count(*), 1) AS late_rate_pct,
       rank() OVER (PARTITION BY col.college_code
                    ORDER BY sum(f.is_late)::numeric / count(*) DESC, c.course_code) AS rank_in_college
FROM mart.fct_lms_event f
JOIN shared.dim_course   c   ON c.course_key    = f.course_key
JOIN shared.dim_college  col ON col.college_key = c.college_key
WHERE f.event_type_key = 3          -- 3 = SUBMIT
GROUP BY col.college_code, c.course_code
ORDER BY col.college_code, rank_in_college;
