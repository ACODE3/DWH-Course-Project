-- TEDW Course Project - Project Group 6 - LMS activity mart
-- Query Analyst: answers to the five LMS business questions.
-- Run after the shared dimensions and mart fact table are loaded:
--   psql -d tedw -f sql/analyst/20_qa_business_questions.sql

\set ON_ERROR_STOP on
\pset pager off

\echo 'Q1. Events per student college and month, with subtotals and a grand total'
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

\echo 'Q1 check. Detail, subtotal and grand totals must agree'
WITH q1_rollup AS (
    SELECT
        GROUPING(col.college_code) AS college_grand,
        GROUPING(d.year_month) AS month_grand,
        GROUPING(et.event_type_code) AS event_type_grand,
        col.college_code,
        d.year_month,
        et.event_type_code,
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
),
totals AS (
    SELECT
        sum(events) FILTER (
            WHERE college_grand = 0
              AND month_grand = 0
              AND event_type_grand = 0
        ) AS detail_total,
        sum(events) FILTER (
            WHERE college_grand = 0
              AND month_grand = 0
              AND event_type_grand = 1
        ) AS college_month_subtotal_total,
        sum(events) FILTER (
            WHERE college_grand = 0
              AND month_grand = 1
              AND event_type_grand = 1
        ) AS college_subtotal_total,
        max(events) FILTER (
            WHERE college_grand = 1
              AND month_grand = 1
              AND event_type_grand = 1
        ) AS grand_total
    FROM q1_rollup
)
SELECT
    detail_total,
    college_month_subtotal_total,
    college_subtotal_total,
    grand_total,
    detail_total - grand_total AS detail_minus_grand,
    college_month_subtotal_total - grand_total AS month_subtotal_minus_grand,
    college_subtotal_total - grand_total AS college_subtotal_minus_grand
FROM totals;

\echo 'Q2. LMS activity by hour of day and day of week'
SELECT
    d.day_of_week,
    d.day_name,
    f.hour_of_day,
    sum(f.event_count) AS events
FROM mart.fct_lms_event f
JOIN shared.dim_date d
  ON d.date_key = f.date_key
GROUP BY d.day_of_week, d.day_name, f.hour_of_day
ORDER BY d.day_of_week, f.hour_of_day;

\echo 'Q3. Course late-submission rate ranked within its college'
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

\echo 'Q4. Students ranked by late submissions and by lowest login count'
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

\echo 'Q5. Daily logins with 7-calendar-day moving average and exam-week flag'
WITH bounds AS (
    SELECT
        min(d.full_date) AS start_date,
        max(d.full_date) AS end_date
    FROM mart.fct_lms_event f
    JOIN shared.dim_date d
      ON d.date_key = f.date_key
),
calendar_dates AS (
    SELECT d.full_date, d.is_exam_week
    FROM shared.dim_date d
    JOIN bounds b
      ON d.full_date BETWEEN b.start_date AND b.end_date
),
daily_logins AS (
    SELECT
        d.full_date,
        sum(f.event_count) AS login_count
    FROM mart.fct_lms_event f
    JOIN mart.dim_event_type et
      ON et.event_type_key = f.event_type_key
    JOIN shared.dim_date d
      ON d.date_key = f.date_key
    WHERE et.event_type_code = 'LOGIN'
    GROUP BY d.full_date
),
login_calendar AS (
    SELECT
        c.full_date,
        c.is_exam_week,
        coalesce(dl.login_count, 0) AS login_count
    FROM calendar_dates c
    LEFT JOIN daily_logins dl
      ON dl.full_date = c.full_date
)
SELECT
    full_date,
    is_exam_week,
    login_count,
    round(
        avg(login_count::numeric) OVER (
            ORDER BY full_date
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ),
        2
    ) AS moving_average_7_days
FROM login_calendar
ORDER BY full_date;
