-- CSELEC1C Course Project (TEDW). Practice data made for this course, not real records.
\set ON_ERROR_STOP on
SET client_min_messages = warning;
-- Change batch for the LMS. Run once, AFTER your first full load. Note your watermark first.
-- The events after the first extract up to May 16, 2026, plus events the mobile app sent late.
-- This source is large, so the rows are in source/csv/lms_events.csv and this file loads them with \copy.
-- Run it from inside the pack folder (the folder that holds source/), in a terminal, not inside psql.

BEGIN;
DO $$ BEGIN IF EXISTS (SELECT 1 FROM src.lms_events WHERE ingested_at >= '2026-05-11') THEN
  RAISE EXCEPTION 'This file was already applied. Run the 01 source file again to start over.'; END IF; END $$;

\copy src.lms_events FROM 'source/csv/lms_events_changes.csv' WITH (FORMAT csv, HEADER true)
COMMIT;
\echo 'Change batch applied.'
