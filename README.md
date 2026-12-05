# TEDW office pack: LMS activity (logins, views, submissions)

CSELEC1C Data Warehousing · Course Project: Thomasian Enterprise Data Warehouse · assigned to **Project Group 6**

Everything your group needs to build this office's data mart is in this folder. Make a new GitHub repository
for your group, copy this folder into it, and work there. The data is practice data made for this course.
It is not real student data.

## What you are given, and what you build

| Given | Where |
|---|---|
| The shared dimensions every mart uses, already loaded with data | `shared/01_shared_dimensions.sql` |
| Your office's raw source data (SQL for `psql`, and the same rows as CSV) | `source/01_lms_source.sql`, `source/csv/` |
| A change batch that arrives after your first load | `source/02_lms_changes.sql` |
| What each source column means and what counts as valid | `docs/00_source_data_dictionary.md` |
| The class standards every group follows | `docs/01_team_contract.md` |
| The bus matrix to fill in your row | `docs/02_bus_matrix.md` |
| What to put in your PDF, criterion by criterion | `docs/03_evidence_checklist.md` |
| How to start a dashboard tool (the dashboard is optional) | `docs/04_dashboard_quick_start.md` |
| Templates | `docs/05_lineage_template.md`, `docs/06_runbook_template.md`, `docs/07_peer_evaluation_form.md` |
| The words used in the project, in plain terms | `docs/08_glossary.md` |

There is **no pre-made mart**. Staging, cleaning, the fact and your own dimensions, the tests, the loads,
the queries, the governed metric, security and the runbook are your work. Reuse the patterns you built in the
Campus Store case study.

## Set up (10 minutes)

You need PostgreSQL 16 with `psql`. In a terminal, inside this folder (not inside `psql`):

```
createdb tedw
psql -d tedw -f shared/01_shared_dimensions.sql
psql -d tedw -f source/01_lms_source.sql
psql -d tedw
```

Each file prints row counts when it finishes. To start over at any time: `dropdb tedw`, then run the commands again.

**Rules for the source.** Schema `src` is the office's system. Read from it, never edit it by hand. Only the
numbered files change it. Run each of them **once**, in order.

**Rules for the shared dimensions.** Schema `shared` is the same for all six groups. Use its keys in your fact.
Do not change its keys or codes. If you think something in it is wrong, tell your teacher.

## What happens in the source, and when

| File | What happened | You use it for |
|---|---|---|
| `source/01_lms_source.sql` | The first extract. Load date to use: **2026-05-10** | First full load, cleaning, tests, audit totals |
| `source/02_lms_changes.sql` | The events after the first extract up to May 16, 2026, plus events that the mobile app sent late (their `event_ts` is older than your watermark, their `ingested_at` is newer). Some events are delivered twice. | Incremental (CDC) load. Write down your watermark **before** you run it |
| A third file, given in class on presentation day | The office's system is upgraded. You are not told what changes. | **Long Test 4**, taken by your group right after the presentations. It is not part of the project PDF |

## Your mart

**Fact table.** `fct_lms_event`, a **transaction** fact with many rows. Grain: **one row per LMS event.**

**Facts.** `event_count` (always 1), and for submissions `is_late` (1 or 0) and `hours_late`.

**Dimensions.** `dim_student`, `dim_course` (`-1` for a login, which belongs to no course), `dim_term`, `dim_date`, plus your own `dim_event_type` and an hour-of-day column or dimension.

This is the starting point, not the finished design. The star schema, the SCD type of each attribute and
the reasons are your group's work (Data Architect).

## Business questions

Your mart must answer five questions. Start from these. You may replace up to two with your own.

| # | Question |
|---|---|
| Q1 | How many events of each type happen per college and per month, with a subtotal at each level and a grand total? |
| Q2 | When is the LMS busiest? Events per hour of the day and per day of the week. |
| Q3 | What is the late-submission rate of each course? Rank the courses within each college. |
| Q4 | Which students submit late most often, and are they also the ones who log in least? |
| Q5 | What is the 7-day moving average of daily logins, and does it rise before exam weeks? |

At least one answer must use `ROLLUP` or `CUBE` with subtotals checked against the grand total, and at least
one must use a window function.

## Your deep-dive topic

**Partitioning or indexing with a benchmark, and incremental loading.** Pick one business question. Record its plan with `EXPLAIN (ANALYZE, BUFFERS)` on the plain fact table, then partition the fact by month or add an index, and record the plan again. Load file 02 with a watermark on `ingested_at`, and show how many late events a watermark on `event_ts` would have missed.

The deep dive is graded inside the rubric criterion it belongs to. `docs/03_evidence_checklist.md` says where.

## Row-level security for this mart

One policy is enough: a college dean role that sees only the events of students in that college. Test it by connecting as that role.

## How you know your numbers are right

You are not given the expected totals. Your proof is your own audit query: source rows = loaded rows
+ rejected rows + duplicates removed, and every difference is explained. Run it after every load.
Your teacher has the expected counts for each step and will compare.

## Files in `source/csv/`

- `lms_assignments.csv`
- `lms_events.csv`
- `lms_events_changes.csv`

The CSV files hold the same rows as the SQL files. Use them if your group loads with dbt or Python.
An empty value in a CSV arrives as `NULL` in the database.
