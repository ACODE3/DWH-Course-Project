-- Safely rerun the complete current source load.
-- Run this after 01 source load and before applying 02 for a clean rerun proof.

\set ON_ERROR_STOP on

-- First load establishes the baseline.
\i sql/etl/30_full_load.sql

DROP TABLE IF EXISTS pg_temp.etl_rerun_before;
CREATE TEMP TABLE etl_rerun_before AS
SELECT count(*) AS before_rows
FROM mart.fct_lms_event;

-- Second load reruns the same source and must produce the same fact total.
\i sql/etl/30_full_load.sql

\echo 'Rerun totals'
SELECT before_rows,
       (SELECT count(*) FROM mart.fct_lms_event) AS after_rows,
       before_rows =
       (SELECT count(*) FROM mart.fct_lms_event) AS totals_equal
FROM pg_temp.etl_rerun_before;
