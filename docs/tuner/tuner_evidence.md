# Performance Tuner evidence (checklist 4.1 to 4.4 and 6.3)

TEDW Course Project · Project Group 5 · LMS activity mart · Performance Tuner

All commands run from the repository folder on PostgreSQL 18.4 (macOS). Add `-w -U postgres -h localhost`
(or your own administrator role) to every `psql`, `pg_dump`, `pg_restore` and `createdb` command.
Times are the 3rd of three runs (warm cache), the same way as in the Lecture 7 lab.

## 4.1 Baseline plan (before tuning)

**Question:** Q3. What is the late-submission rate of each course? Rank the courses within each college.
**Script:** `sql/tuner/01_q3_benchmark.sql` (settings as in Lecture 7: `max_parallel_workers_per_gather = 0`, `work_mem = '4MB'`).

The plan reads the whole fact with a **Seq Scan** (1,704 pages), throws away 119,199 of 134,416 rows with the
filter `event_type_key = 3`, then joins the 15,217 submissions to `dim_course` and `dim_college` with two
**Hash Joins** and groups them with a **HashAggregate**. Every page was already in memory (`shared hit`).

**Why the filter is on the fact's own key.** With `WHERE et.event_type_code = 'SUBMIT'` through the
`dim_event_type` join, the planner could not tell which key it would get and guessed 158 submissions instead
of 15,217. It then chose nested loops that looked up `dim_college` once per row (30,434 of 32,200 buffers),
and an index on the fact could not help. With `f.event_type_key = 3` (key 3 is fixed as SUBMIT in
`sql/mart/01_create_mart_tables.sql`) the estimate was close (15,467) and the plan used Hash Joins.

## 4.2 One improvement: a covering index

**Script:** `sql/tuner/02_add_index.sql`

```sql
CREATE INDEX IF NOT EXISTS ix_fct_lms_event_type_course
    ON mart.fct_lms_event (event_type_key, course_key)
    INCLUDE (is_late);
VACUUM (ANALYZE) mart.fct_lms_event;
```

The index starts with `event_type_key`, so PostgreSQL jumps straight to the submissions. `course_key` and
`is_late` are inside the index, so Q3 is answered from the index alone: an **Index Only Scan** with
`Heap Fetches: 0`. `VACUUM` marks the table pages as all-visible, which an Index Only Scan needs.
Cost of the index: 520 pages (4,160 kB), built in 71 ms, plus 32 ms for `VACUUM (ANALYZE)`.
The full load empties the fact with `TRUNCATE`, which keeps the index, so a rerun does not remove it.

We chose an index and not a monthly partition: a partitioned table must have the partition column inside every
unique key, which would break `UNIQUE (event_id)` that the ETL load relies on, and Q3 has no month filter.

## 4.3 Before and after

| Q3, 3rd run | How the fact is read | Buffers (fact) | Buffers (whole query) | Execution time |
|---|---|---|---|---|
| Before | Seq Scan, 119,199 rows removed by the filter | 1,704 | 1,706 | 15.5 ms |
| After | Index Only Scan on `ix_fct_lms_event_type_course`, Heap Fetches 0 | 62 | 64 | 10.4 ms |

Buffers fell by about 96% and time by about a third. Most of the time left is hashing and grouping 15,217
rows, and the table was already in memory before, so time falls less than buffers.

**Compared with the Lecture 7 fact** (`sql/tuner/03_compare_lecture7.sql`):

| Fact table | Rows | Pages | Size | Rows per page | Indexes |
|---|---|---|---|---|---|
| `tedw: mart.fct_lms_event` | 134,416 | 1,704 | 13 MB | 78.9 | 3 |
| `lecture7: fact_enrollment` | 500,000 | 2,720 | 21 MB | 183.8 | 0 |

Our fact has about a quarter of the rows of the Lecture 7 fact but about two thirds of its pages, because each
LMS row is wider (text ids and three timestamps): 79 rows fit on a page against 184. A full scan still reads
every page, so the index helps the same way it did in the lab: Q3 went from 1,704 table pages to 62 index pages.

## 4.4 Deep dive: incremental loading and the watermark

**Script:** `sql/etl/80_event_ts_watermark_check.sql` (run after `source/02_lms_changes.sql` and
`sql/etl/40_incremental_load.sql`). Both watermarks come from the data:

| Watermark before file 02 | Value | Where it comes from |
|---|---|---|
| `ingested_at` (used by the load) | 2026-05-09 18:00:15 | `audit.load_runs.watermark_before` of the first INCREMENTAL run |
| `event_ts` (the one we compare) | 2026-05-09 17:59:24 | newest `event_ts` of the rows loaded before file 02 |

| File 02 | Count |
|---|---|
| Source rows after the `ingested_at` watermark | 4,844 |
| Distinct events (150 were delivered twice) | 4,694 |
| Loaded into the fact by the `ingested_at` watermark | 4,694 |
| **Late events an `event_ts` watermark would miss** | **300** (118 LOGIN, 182 VIEW) |

The late events happened between 4 and 17 days before they reached the LMS database, for example
`EV0138811`: `event_ts` 2026-04-26 12:11:24, `ingested_at` 2026-05-14 02:00:00. A load that reads only rows with
`event_ts` after 17:59:24 would skip all 300 without any error. The watermark after the load is
2026-05-16 23:55:33 (`audit.load_watermark`).

The Q3 index kept working after the incremental load: Index Only Scan, 64 buffers.

## 6.3 Recovery drill

Done on a copy (`tedw_drill`), never on the working database. Checklist script:
`sql/tuner/04_restore_checklist.sql` (run at every stage).

| Step | Command | Time |
|---|---|---|
| 1. Back up the working database | `time pg_dump -Fc -d tedw -f ../drill_tedw_20261208.dump` (file size 10 MB) | 1.919 s |
| 2. Restore the whole backup into a new copy | `createdb tedw_drill`; `time pg_restore -d tedw_drill ../drill_tedw_20261208.dump` | 0.919 s |
| 3. Break it on purpose | `psql -d tedw_drill -c "DROP TABLE mart.fct_lms_event CASCADE;"` (the CASCADE also dropped the view `mart.v_lms_event_count`) | |
| 4. Restore the one table | `time pg_restore -d tedw_drill -n mart -t fct_lms_event ../drill_tedw_20261208.dump` | 0.331 s |
| 5. Restore what is attached to it | `pg_restore -l ../drill_tedw_20261208.dump \| grep -E "fct_lms_event\|v_lms_event_count" \| grep -vE " TABLE (DATA )?mart fct_lms_event " > ../drill_repair.list`; `time pg_restore -d tedw_drill -L ../drill_repair.list ../drill_tedw_20261208.dump` | 0.203 s |
| 6. Check | `sql/tuner/04_restore_checklist.sql`, then `sql/mart/90_design_checks.sql` (all problem_rows 0) | |

Restore time for the lost table: 0.331 + 0.203 = 0.534 s, plus the two checks.

**The checklist at each stage**

| Stage | Table | Numbering | PK | Unique | FKs | Checks | Indexes | RLS | Policies | Dean grant | View | Rows | Dean sees |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `tedw` before | yes | yes | 1 | 1 | 5 | 7 | 3 | on | 1 | 1 | yes | 139,110 | 34,776 |
| `tedw_drill` after full restore | yes | yes | 1 | 1 | 5 | 7 | 3 | on | 1 | 1 | yes | 139,110 | 34,776 |
| After the DROP | no | no | 0 | 0 | 0 | 0 | 0 | off | 0 | 0 | no | none | none |
| After the one-table restore | yes | **no** | **0** | **0** | **0** | 7 | **0** | **off** | **0** | 1 | **no** | 139,110 | **139,110** |
| After restoring the attached parts | yes | yes | 1 | 1 | 5 | 7 | 3 | on | 1 | 1 | yes | 139,110 | 34,776 |

Totals before and after: 139,110 rows, 139,110 events, 3,027 late submissions, highest `event_key` 139,110,
newest `ingested_at` 2026-05-16 23:55:33. The metric view also reads 139,110 events again.

**What we had to re-create after the one-table restore** (all from the same backup, step 5):

- the numbering of `event_key` (the identity sequence and its current value, so the next load continues at 139,111)
- the primary key and the unique key on `event_id`
- the 5 foreign keys to `dim_date`, `dim_term`, `dim_student`, `dim_course` and `dim_event_type`
- the Q3 index `ix_fct_lms_event_type_course`
- the governed metric view `mart.v_lms_event_count`, dropped by the CASCADE
- row-level security and the dean policy `dean_student_college_scope`

**The danger we found.** The one-table restore brought back the dean's `SELECT` grant but not row-level
security, so the CCS dean role saw all 139,110 events instead of 34,776. A restore is finished when the
checklist matches the last good run, not when the rows come back.

**Roles are not in the backup.** `tedw_lms_dean_ccs` belongs to the PostgreSQL server, not to `tedw`. The drill
worked because the role already existed on this server. On a new server, create the roles first
(`CREATE ROLE tedw_lms_dean_ccs NOLOGIN NOSUPERUSER NOBYPASSRLS;`, or restore a `pg_dumpall --globals-only` file),
then restore the database. Otherwise the restore reports errors on the grant and the policy for the missing role.
