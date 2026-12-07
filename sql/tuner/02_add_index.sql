-- TEDW Course Project · Project Group 5 · LMS activity mart · Performance Tuner
-- Checklist 4.2: one improvement, an index on the fact table.
--
-- Run it once, after the full load, from the repository folder:
--   psql -w -U postgres -h localhost -d tedw -f sql/tuner/02_add_index.sql
-- Safe to run again: IF NOT EXISTS skips an index that is already there.
-- The full load (sql/etl/30_full_load.sql) empties the fact with TRUNCATE, which keeps the index,
-- so a rerun does not remove it.
--
-- Why this index:
--   Q3 reads only submissions (event_type_key = 3), about 11% of the fact, and needs only
--   course_key and is_late from each row. The index is sorted by event_type_key, so PostgreSQL
--   can jump straight to the submissions. course_key is the second key column and is_late is
--   stored in the index (INCLUDE), so the query can be answered from the index alone
--   (an Index Only Scan) without reading the table pages.
--
-- Why not a partition by month: a partitioned table must have the partition column inside every
-- unique key, which would break UNIQUE (event_id) that the ETL load relies on. Q3 also has no
-- month filter, so a partition would not help this question.

\set ON_ERROR_STOP on
\pset pager off
\timing on

CREATE INDEX IF NOT EXISTS ix_fct_lms_event_type_course
    ON mart.fct_lms_event (event_type_key, course_key)
    INCLUDE (is_late);

-- VACUUM marks the table pages as all-visible, so an Index Only Scan does not need to visit
-- the table to check each row. ANALYZE refreshes the statistics the planner uses.
VACUUM (ANALYZE) mart.fct_lms_event;

\timing off

\echo 'Indexes on mart.fct_lms_event and their size'
SELECT i.indexrelid::regclass                      AS index_name,
       pg_size_pretty(pg_relation_size(i.indexrelid)) AS index_size,
       pg_relation_size(i.indexrelid) / current_setting('block_size')::int AS index_pages
FROM pg_index i
WHERE i.indrelid = 'mart.fct_lms_event'::regclass
ORDER BY index_name;
