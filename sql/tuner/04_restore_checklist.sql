-- TEDW Course Project · Project Group 5 · LMS activity mart · Performance Tuner
-- Checklist 6.3: the restore checklist for the recovery drill.
-- It checks the fact table and everything attached to it, so a restore is finished only when the
-- checks pass, not when the rows come back (Module 8, Lineage, Backup and Recovery).
--
-- Run it before the break, after the break, and after each restore step, on any copy of the mart:
--   psql -w -U postgres -h localhost -d tedw_drill -f sql/tuner/04_restore_checklist.sql
-- It only reads. It works even when mart.fct_lms_event is missing.

\set ON_ERROR_STOP on
\pset pager off

SELECT to_regclass('mart.fct_lms_event') IS NOT NULL AS fact_exists,
       to_regclass('mart.v_lms_event_count') IS NOT NULL AS view_exists,
       EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'tedw_lms_dean_ccs') AS dean_role_exists
\gset

\echo 'Part 1. What is attached to mart.fct_lms_event'
SELECT current_database()                                         AS database_name,
       :'fact_exists'::boolean                                    AS fact_table_exists,
       coalesce((SELECT a.attidentity <> ''
                 FROM pg_attribute a
                 WHERE a.attrelid = to_regclass('mart.fct_lms_event')
                   AND a.attname = 'event_key'), false)           AS event_key_numbering,
       (SELECT count(*) FROM pg_constraint
        WHERE conrelid = to_regclass('mart.fct_lms_event') AND contype = 'p') AS primary_keys,
       (SELECT count(*) FROM pg_constraint
        WHERE conrelid = to_regclass('mart.fct_lms_event') AND contype = 'u') AS unique_keys,
       (SELECT count(*) FROM pg_constraint
        WHERE conrelid = to_regclass('mart.fct_lms_event') AND contype = 'f') AS foreign_keys,
       (SELECT count(*) FROM pg_constraint
        WHERE conrelid = to_regclass('mart.fct_lms_event') AND contype = 'c') AS check_rules,
       (SELECT count(*) FROM pg_indexes
        WHERE schemaname = 'mart' AND tablename = 'fct_lms_event')        AS indexes,
       coalesce((SELECT relrowsecurity FROM pg_class
                 WHERE oid = to_regclass('mart.fct_lms_event')), false)   AS rls_enabled,
       (SELECT count(*) FROM pg_policies
        WHERE schemaname = 'mart' AND tablename = 'fct_lms_event')        AS policies,
       (SELECT count(*) FROM information_schema.role_table_grants
        WHERE table_schema = 'mart' AND table_name = 'fct_lms_event'
          AND grantee = 'tedw_lms_dean_ccs')                              AS dean_grants,
       :'view_exists'::boolean                                    AS metric_view_exists;

\if :fact_exists
    \echo 'Part 2. Totals of the fact table'
    SELECT count(*)            AS fact_rows,
           sum(event_count)    AS events,
           sum(is_late)        AS late_submissions,
           max(event_key)      AS highest_event_key,
           max(ingested_at)    AS newest_ingested_at
    FROM mart.fct_lms_event;
\else
    \echo 'Part 2. mart.fct_lms_event is missing, so there are no totals.'
\endif

\if :view_exists
    \echo 'Part 3. The governed metric read through mart.v_lms_event_count'
    SELECT sum(event_count) AS events_in_metric_view
    FROM mart.v_lms_event_count;
\else
    \echo 'Part 3. mart.v_lms_event_count is missing.'
\endif

SELECT :'fact_exists'::boolean AND :'dean_role_exists'::boolean
       AND EXISTS (SELECT 1 FROM information_schema.role_table_grants
                   WHERE table_schema = 'mart' AND table_name = 'fct_lms_event'
                     AND grantee = 'tedw_lms_dean_ccs' AND privilege_type = 'SELECT') AS dean_can_read
\gset

\if :dean_can_read
    \echo 'Part 4. Rows the CCS dean role can see (it should be fewer than the fact rows)'
    SET ROLE tedw_lms_dean_ccs;
    SELECT current_user AS database_role, count(*) AS visible_events
    FROM mart.fct_lms_event;
    RESET ROLE;
\else
    \echo 'Part 4. The CCS dean role cannot read mart.fct_lms_event here, so there is nothing to test.'
\endif
