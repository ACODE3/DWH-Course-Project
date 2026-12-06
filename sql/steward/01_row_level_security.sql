\set ON_ERROR_STOP on
\pset pager off

CREATE SCHEMA IF NOT EXISTS security;

SELECT 'CREATE ROLE tedw_lms_dean_ccs NOLOGIN NOSUPERUSER NOBYPASSRLS'
WHERE NOT EXISTS (
    SELECT 1
    FROM pg_roles
    WHERE rolname = 'tedw_lms_dean_ccs'
) \gexec

CREATE TABLE IF NOT EXISTS security.dean_college_access (
    role_name name PRIMARY KEY,
    college_key integer NOT NULL REFERENCES shared.dim_college (college_key)
);

INSERT INTO security.dean_college_access (role_name, college_key)
SELECT 'tedw_lms_dean_ccs', college_key
FROM shared.dim_college
WHERE college_code = 'CCS'
ON CONFLICT (role_name) DO UPDATE
SET college_key = EXCLUDED.college_key;

CREATE OR REPLACE VIEW security.v_lms_dean_student_scope
WITH (security_barrier = true)
AS
SELECT s.student_key
FROM shared.dim_student s
JOIN shared.dim_program p ON p.program_key = s.program_key
JOIN security.dean_college_access a ON a.college_key = p.college_key
WHERE pg_has_role(session_user, a.role_name, 'member');

REVOKE SELECT ON shared.dim_student,
                 shared.dim_program,
                 shared.dim_college,
                 security.dean_college_access
FROM tedw_lms_dean_ccs;

GRANT USAGE ON SCHEMA mart, security TO tedw_lms_dean_ccs;
GRANT SELECT ON mart.fct_lms_event,
                security.v_lms_dean_student_scope
TO tedw_lms_dean_ccs;

ALTER TABLE mart.fct_lms_event ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS dean_student_college_scope ON mart.fct_lms_event;
CREATE POLICY dean_student_college_scope
ON mart.fct_lms_event
FOR SELECT
TO tedw_lms_dean_ccs
USING (
    EXISTS (
        SELECT 1
        FROM security.v_lms_dean_student_scope s
        WHERE s.student_key = mart.fct_lms_event.student_key
    )
);

\echo 'Owner row count (owner bypasses RLS)'
SELECT current_user AS database_role, count(*) AS visible_events
FROM mart.fct_lms_event;

SET SESSION AUTHORIZATION tedw_lms_dean_ccs;

\echo 'Dean role row count and out-of-scope check (CCS only)'
SELECT current_user AS database_role, count(*) AS visible_events
FROM mart.fct_lms_event;

SELECT count(*) AS out_of_scope_events
FROM mart.fct_lms_event f
WHERE NOT EXISTS (
    SELECT 1
    FROM security.v_lms_dean_student_scope s
    WHERE s.student_key = f.student_key
);

SELECT has_table_privilege(current_user, 'shared.dim_student', 'SELECT')
    AS can_read_student_dimension;

RESET SESSION AUTHORIZATION;
