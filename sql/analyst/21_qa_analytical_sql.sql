-- TEDW Course Project - Project Group 6 - LMS activity mart
-- Query Analyst: analytical SQL evidence.
-- Run after the shared dimensions and mart fact table are loaded:
--   psql -d tedw -f sql/analyst/21_qa_analytical_sql.sql

\set ON_ERROR_STOP on
\pset pager off

\echo 'Governed metric 1: total LMS events from mart.v_lms_event_count'
SELECT sum(event_count) AS governed_event_count
FROM mart.v_lms_event_count;

\echo 'Governed metric 2: same total by summing the view with a ROLLUP grand total'
SELECT sum(event_count) AS governed_event_count
FROM (
    SELECT
        GROUPING(college_code, year_month) AS rollup_grand,
        sum(event_count) AS event_count
    FROM mart.v_lms_event_count
    GROUP BY ROLLUP (college_code, year_month)
) r
WHERE rollup_grand = 3;

\echo 'Analytical SQL 1: ROLLUP answer for events by student college, month and event type'
SELECT
    CASE
        WHEN GROUPING(col.college_code) = 1 THEN 'ALL COLLEGES'
        ELSE col.college_code
    END AS college,
    CASE
        WHEN GROUPING(d.year_month) = 1 THEN 'ALL MONTHS'
        ELSE d.year_month
    END AS year_month,
    CASE
        WHEN GROUPING(et.event_type_code) = 1 THEN 'ALL EVENT TYPES'
        ELSE et.event_type_code
    END AS event_type,
    sum(f.event_count) AS events
FROM mart.fct_lms_event f
JOIN shared.dim_date d
  ON d.date_key = f.date_key
JOIN shared.dim_student s
  ON s.student_key = f.student_key
JOIN shared.dim_program p
  ON p.program_key = s.program_key
JOIN shared.dim_college col
  ON col.college_key = p.college_key
JOIN mart.dim_event_type et
  ON et.event_type_key = f.event_type_key
GROUP BY ROLLUP (
    col.college_code,
    d.year_month,
    et.event_type_code
)
ORDER BY
    GROUPING(col.college_code),
    col.college_code,
    GROUPING(d.year_month),
    d.year_month,
    GROUPING(et.event_type_code),
    et.event_type_code;

\echo 'Analytical SQL check: ROLLUP detail total equals the grand total'
WITH rollup_result AS (
    SELECT
        GROUPING(col.college_code) AS college_grand,
        GROUPING(d.year_month) AS month_grand,
        GROUPING(et.event_type_code) AS event_type_grand,
        sum(f.event_count) AS events
    FROM mart.fct_lms_event f
    JOIN shared.dim_date d
      ON d.date_key = f.date_key
    JOIN shared.dim_student s
      ON s.student_key = f.student_key
    JOIN shared.dim_program p
      ON p.program_key = s.program_key
    JOIN shared.dim_college col
      ON col.college_key = p.college_key
    JOIN mart.dim_event_type et
      ON et.event_type_key = f.event_type_key
    GROUP BY ROLLUP (
        col.college_code,
        d.year_month,
        et.event_type_code
    )
)
SELECT
    sum(events) FILTER (
        WHERE college_grand = 0
          AND month_grand = 0
          AND event_type_grand = 0
    ) AS detail_total,
    max(events) FILTER (
        WHERE college_grand = 1
          AND month_grand = 1
          AND event_type_grand = 1
    ) AS grand_total,
    sum(events) FILTER (
        WHERE college_grand = 0
          AND month_grand = 0
          AND event_type_grand = 0
    ) - max(events) FILTER (
        WHERE college_grand = 1
          AND month_grand = 1
          AND event_type_grand = 1
    ) AS difference
FROM rollup_result;

\echo 'Analytical SQL 2: rank courses by late-submission rate within college'
WITH course_submissions AS (
    SELECT
        col.college_code,
        c.course_code,
        c.course_title,
        count(*) AS submission_count,
        sum(f.is_late) AS late_submission_count,
        avg(f.is_late::numeric) AS late_submission_rate
    FROM mart.fct_lms_event f
    JOIN mart.dim_event_type et
      ON et.event_type_key = f.event_type_key
    JOIN shared.dim_course c
      ON c.course_key = f.course_key
    JOIN shared.dim_college col
      ON col.college_key = c.college_key
    WHERE et.event_type_code = 'SUBMIT'
      AND f.is_late IS NOT NULL
    GROUP BY col.college_code, c.course_code, c.course_title
)
SELECT
    college_code,
    course_code,
    course_title,
    submission_count,
    late_submission_count,
    round(late_submission_rate, 4) AS late_submission_rate,
    rank() OVER (
        PARTITION BY college_code
        ORDER BY late_submission_rate DESC
    ) AS rank_within_college
FROM course_submissions
ORDER BY college_code, rank_within_college, course_code;

\echo 'Analytical SQL 3: rank students by late-submission rate and login count'
WITH student_totals AS (
    SELECT
        s.student_id,
        s.full_name,
        col.college_code,
        count(*) FILTER (
            WHERE et.event_type_code = 'SUBMIT'
        ) AS submission_count,
        coalesce(
            sum(f.is_late) FILTER (
                WHERE et.event_type_code = 'SUBMIT'
            ),
            0
        ) AS late_submission_count,
        count(*) FILTER (
            WHERE et.event_type_code = 'LOGIN'
        ) AS login_count
    FROM mart.fct_lms_event f
    JOIN mart.dim_event_type et
      ON et.event_type_key = f.event_type_key
    JOIN shared.dim_student s
      ON s.student_key = f.student_key
    JOIN shared.dim_program p
      ON p.program_key = s.program_key
    JOIN shared.dim_college col
      ON col.college_key = p.college_key
    GROUP BY s.student_id, s.full_name, col.college_code
),
student_rates AS (
    SELECT
        student_id,
        full_name,
        college_code,
        submission_count,
        late_submission_count,
        login_count,
        late_submission_count::numeric
            / nullif(submission_count, 0) AS late_submission_rate
    FROM student_totals
)
SELECT
    student_id,
    full_name,
    college_code,
    submission_count,
    late_submission_count,
    round(late_submission_rate, 4) AS late_submission_rate,
    login_count,
    rank() OVER (
        ORDER BY late_submission_rate DESC
    ) AS late_submission_rank,
    rank() OVER (
        ORDER BY login_count ASC
    ) AS login_rank_lowest_first
FROM student_rates
WHERE submission_count > 0
ORDER BY late_submission_rank, login_rank_lowest_first, student_id;
