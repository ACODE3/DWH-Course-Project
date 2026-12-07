-- TEDW Course Project · Project Group 5 · LMS activity mart · Performance Tuner
-- Checklist 4.3: compare our fact table with the 500,000-row fact table of lecture7_db.sql
-- (the Joins, Sorting and Memory lab).
--
-- Run it from the repository folder:
--   psql -w -U postgres -h localhost -d tedw -f sql/tuner/03_compare_lecture7.sql
-- It needs the lecture7 database from the lab (createdb lecture7; psql -d lecture7 -f lecture7_db.sql).
-- It only reads. Evidence only: it is not part of the load.
--
-- Pages are what EXPLAIN (ANALYZE, BUFFERS) counts as buffers. One page is 8 kB.
-- A Seq Scan reads every page of the table, so the page count is the cost of reading it all.

\set ON_ERROR_STOP on
\pset pager off

\echo 'Our fact table: tedw, mart.fct_lms_event'
SELECT 'tedw: mart.fct_lms_event'                                         AS fact_table,
       count(*)                                                           AS row_count,
       pg_relation_size('mart.fct_lms_event') / current_setting('block_size')::int AS table_pages,
       pg_size_pretty(pg_relation_size('mart.fct_lms_event'))             AS table_size,
       round(count(*)::numeric
             / (pg_relation_size('mart.fct_lms_event') / current_setting('block_size')::int), 1) AS rows_per_page,
       (SELECT count(*) FROM pg_index WHERE indrelid = 'mart.fct_lms_event'::regclass) AS index_count
FROM mart.fct_lms_event;

\connect lecture7

\echo 'Lecture 7 fact table: lecture7, public.fact_enrollment'
SELECT 'lecture7: fact_enrollment'                                        AS fact_table,
       count(*)                                                           AS row_count,
       pg_relation_size('fact_enrollment') / current_setting('block_size')::int AS table_pages,
       pg_size_pretty(pg_relation_size('fact_enrollment'))                AS table_size,
       round(count(*)::numeric
             / (pg_relation_size('fact_enrollment') / current_setting('block_size')::int), 1) AS rows_per_page,
       (SELECT count(*) FROM pg_index WHERE indrelid = 'fact_enrollment'::regclass) AS index_count
FROM fact_enrollment;
