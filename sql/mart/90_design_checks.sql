-- TEDW Course Project · Project Group 6 · LMS activity mart
-- Design checks, by the Data Architect.
-- Run after every load of mart.fct_lms_event. Every check prints problem_rows, and every number must be 0.
--   psql -d tedw -f sql/mart/90_design_checks.sql
-- Use it when you review the ETL Engineer's pull request, and paste the output into the PDF (evidence 3.3).

\pset pager off

\echo '1. Grain: one row per event_id (no duplicates)'
SELECT count(*) - count(DISTINCT event_id) AS problem_rows FROM mart.fct_lms_event;

\echo '2. No missing keys, and every key exists in its dimension'
SELECT count(*) AS problem_rows
FROM mart.fct_lms_event f
LEFT JOIN shared.dim_date     d ON d.date_key = f.date_key
LEFT JOIN shared.dim_term     t ON t.term_key = f.term_key
LEFT JOIN shared.dim_student  s ON s.student_key = f.student_key
LEFT JOIN shared.dim_course   c ON c.course_key = f.course_key
LEFT JOIN mart.dim_event_type e ON e.event_type_key = f.event_type_key
WHERE d.date_key IS NULL OR t.term_key IS NULL OR s.student_key IS NULL
   OR c.course_key IS NULL OR e.event_type_key IS NULL;

\echo '3. A LOGIN has course_key -1, and a VIEW or SUBMIT has a real course'
SELECT count(*) AS problem_rows
FROM mart.fct_lms_event f JOIN mart.dim_event_type e USING (event_type_key)
WHERE (e.event_type_code = 'LOGIN' AND f.course_key <> -1)
   OR (e.event_type_code <> 'LOGIN' AND f.course_key = -1);

\echo '4. Only a SUBMIT has is_late and hours_late'
SELECT count(*) AS problem_rows
FROM mart.fct_lms_event f JOIN mart.dim_event_type e USING (event_type_key)
WHERE (e.event_type_code = 'SUBMIT') <> (f.is_late IS NOT NULL);

\echo '5. SCD Type 2: each event uses the student row that was valid on the event date'
SELECT count(*) AS problem_rows
FROM mart.fct_lms_event f
JOIN shared.dim_date d    ON d.date_key = f.date_key
JOIN shared.dim_student s ON s.student_key = f.student_key
WHERE NOT (d.full_date >= s.valid_from AND d.full_date < s.valid_to);

\echo '6. The term comes from the event date'
SELECT count(*) AS problem_rows
FROM mart.fct_lms_event f JOIN shared.dim_date d USING (date_key)
WHERE f.term_key <> d.term_key;

\echo '7. No unknown student (-1): the ADR says those events are rejected, not loaded'
SELECT count(*) AS problem_rows FROM mart.fct_lms_event WHERE student_key = -1;

\echo '8. Information: events of students who shifted program, before and after the shift'
SELECT CASE WHEN s.is_current THEN 'after shift (new program)' ELSE 'before shift (old program)' END AS student_row,
       count(*) AS events
FROM mart.fct_lms_event f
JOIN shared.dim_student s ON s.student_key = f.student_key
WHERE s.student_id IN (SELECT student_id FROM shared.dim_student GROUP BY student_id HAVING count(*) > 1)
GROUP BY 1 ORDER BY 1;

\echo '9. Information: events per college of the student (the definition of "college" in Q1 and the dean policy)'
SELECT col.college_code, count(*) AS events
FROM mart.fct_lms_event f
JOIN shared.dim_student s   ON s.student_key = f.student_key
JOIN shared.dim_program p   ON p.program_key = s.program_key
JOIN shared.dim_college col ON col.college_key = p.college_key
GROUP BY ROLLUP (col.college_code)
ORDER BY col.college_code NULLS LAST;
