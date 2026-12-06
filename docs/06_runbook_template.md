# LMS activity mart runbook

| Situation | What to do | Command or file |
|---|---|---|
| First load on a fresh laptop | From the repository root, create the database and load the shared dimensions, source, and initial ETL. Run the mart checks. | `createdb tedw`; `psql -d tedw -f shared/01_shared_dimensions.sql`; `psql -d tedw -f source/01_lms_source.sql`; `psql -d tedw -f sql/etl/30_full_load.sql`; `psql -d tedw -f sql/mart/90_design_checks.sql` |
| A new change file arrives | Record the current `ingested_at` watermark first. Apply each numbered source change file once, then run incremental ETL and the mart checks. | `SELECT max(ingested_at) FROM mart.fct_lms_event;`; `psql -d tedw -f source/02_lms_changes.sql`; `psql -d tedw -f sql/etl/40_incremental_load.sql`; `psql -d tedw -f sql/mart/90_design_checks.sql` |
| A test fails or freshness alerts | Stop downstream reporting. Inspect test results, reject reasons, source freshness and audit difference; agree a rule/source correction with the ETL Engineer. Do not edit `src` rows by hand. | Query `audit.test_results`, `rej.rej_lms_events` and `audit.load_runs`; after incremental loads, run `sql/steward/03_incremental_quality_tests.sql` |
| The load stopped halfway | Check the `psql` error and latest audit row. The load scripts use transactions; fix the cause, then rerun the appropriate ETL file only if the failed transaction rolled back. Do not reapply a committed source change file. | `SELECT * FROM audit.load_runs ORDER BY load_id DESC LIMIT 3;`; use `sql/etl/30_full_load.sql` or `sql/etl/40_incremental_load.sql` as appropriate |
| Run the whole load again safely | For baseline rerun evidence, run this before applying `source/02_lms_changes.sql`. Compare fact totals before and after. | `psql -d tedw -f sql/etl/60_rerun_full.sql` |
| Take a backup | Use the PostgreSQL custom archive format; keep the backup outside the repository and restrict access. | `pg_dump -d tedw -Fc -f tedw.backup` |
| Restore after a table is lost | Restore to a new scratch database first, then compare fact counts and audit totals before any production recovery. | `createdb tedw_restore_test`; `pg_restore -d tedw_restore_test tedw.backup`; compare `SELECT count(*) FROM mart.fct_lms_event;` |
| The source adds or renames a column | Stop the load, compare source and staging columns, update the staging mapping and tests in a reviewed PR, then rerun schema checks. Never alter shared dimension keys. | `psql -d tedw -f sql/etl/70_schema_check.sql` |
| Verify dean row-level security | Run the security script as a database administrator. It demonstrates the owner count and a CCS-only dean role count. | `psql -d tedw -f sql/steward/01_row_level_security.sql` |

**Ownership:** ETL Engineer (Vincent) runs and repairs loads; Data Steward (Jerold) reviews quality, rejects,
audit totals and security; Data Architect (Angelo) is the backup for recovery coordination. In this team's
environment, explicitly pass `-U postgres` to `psql`, `createdb`, `pg_dump` and `pg_restore`; substitute the
database administrator role used on another machine.
