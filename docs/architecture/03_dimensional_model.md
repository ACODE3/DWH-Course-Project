# 2. Dimensional model and SCD design: LMS activity mart

**Group:** Project Group 5 · **Owner:** Data Architect · **Tables:** `sql/mart/01_create_mart_tables.sql`

## 2.1 Grain and fact type

**Grain:** one row of `mart.fct_lms_event` is one LMS event (one login, one page view or one assignment
submission) by one student, identified by its LMS `event_id` after duplicate deliveries are removed.

**Fact type:** transaction fact. A row is added when the event happens and is never changed afterwards.

## 2.2 Star schema

![Star schema of the LMS activity mart](star_schema.png)

The same model as a Mermaid diagram (GitHub draws it):

```mermaid
erDiagram
    fct_lms_event }o--|| dim_date : "date_key"
    fct_lms_event }o--|| dim_term : "term_key"
    fct_lms_event }o--|| dim_student : "student_key (row valid on event date)"
    fct_lms_event }o--|| dim_course : "course_key (-1 for LOGIN)"
    fct_lms_event }o--|| dim_event_type : "event_type_key"
    dim_student }o--|| dim_program : "program_key"
    dim_program }o--|| dim_college : "student's college"
    dim_course }o--|| dim_college : "course's college"

    fct_lms_event {
        bigint event_key PK
        int date_key FK
        int term_key FK
        int student_key FK
        int course_key FK
        smallint event_type_key FK
        smallint hour_of_day "0 to 23"
        text event_id UK "degenerate"
        text assignment_id "degenerate, SUBMIT only"
        smallint event_count "measure, always 1"
        smallint is_late "measure, 1 or 0, SUBMIT only"
        numeric hours_late "measure, SUBMIT only"
        timestamp event_ts
        timestamp due_ts
        timestamp ingested_at "watermark"
    }
    dim_event_type {
        smallint event_type_key PK
        text event_type_code UK "LOGIN, VIEW, SUBMIT"
        text event_type_name
        boolean is_course_event
        boolean has_deadline
    }
    dim_student {
        int student_key PK
        text student_id "business key"
        int program_key FK "SCD Type 2"
        date valid_from
        date valid_to
        boolean is_current
    }
    dim_date {
        int date_key PK
        date full_date
        text day_name
        text year_month
        boolean is_exam_week
    }
    dim_term {
        int term_key PK
        text term_code
    }
    dim_course {
        int course_key PK
        text course_code
        int college_key FK
    }
    dim_program {
        int program_key PK
        int college_key FK
    }
    dim_college {
        int college_key PK
        text college_code
    }
```

### Fact columns

| Column | Kind | Meaning |
|---|---|---|
| `event_key` | surrogate key | Made by the warehouse. The team contract says source codes are never used as keys |
| `date_key`, `term_key`, `student_key`, `course_key`, `event_type_key` | dimension keys | Every key exists in its dimension (foreign keys) |
| `hour_of_day` | attribute | 0 to 23, taken from `event_ts`, for Q2 |
| `event_id` | degenerate dimension | The LMS id. `UNIQUE`, so a duplicate delivery can never become a second row |
| `assignment_id` | degenerate dimension | SUBMIT only. Kept for tracing; no question needs assignment attributes |
| `event_count` | measure, fully additive | Always 1. `SUM(event_count)` counts events |
| `is_late` | measure, additive | SUBMIT only: 1 if `event_ts` is after `due_ts`, else 0. `SUM` = late submissions, `AVG` = late rate |
| `hours_late` | measure, additive | SUBMIT only: hours after the deadline, 0 when on time |
| `event_ts`, `due_ts` | times | Cleaned event time and the deadline, so `is_late` can always be recomputed |
| `ingested_at`, `loaded_at` | audit | `ingested_at` is the watermark for the incremental load |

The table also checks itself: `date_key` and `hour_of_day` must match `event_ts`, and the four SUBMIT columns are
either all filled or all empty.

## 2.3 SCD type of each attribute

The shared dimensions are given and we do not change them. This table says how each attribute behaves and why
that suits our mart.

| Dimension | Attribute | SCD type | Reason |
|---|---|---|---|
| `shared.dim_student` | `program_key` (and through it the college) | **Type 2** | A student who shifts program must keep their old events under the old program and college. 24 students shifted on 2025-12-15; 4,503 of their events happened before the shift. |
| `shared.dim_student` | `full_name` | Type 1 | A name change is a correction. No question needs the old name. |
| `shared.dim_student` | `year_level` | Type 1 | No LMS question groups by year level, so its history is not worth extra rows. |
| `shared.dim_program` | `program_name`, `college_key` | Type 1 | Program names and their college are fixed for the school year; a fix overwrites. |
| `shared.dim_college` | `college_name` | Type 1 | A correction only. The five college codes never change. |
| `shared.dim_course` | `course_title`, `units`, `college_key` | Type 1 | Catalogue corrections. No question compares a course before and after a change. |
| `shared.dim_term` | `term_name`, `start_date`, `end_date` | Type 1 | The calendar is fixed; a wrong date is corrected in place. |
| `shared.dim_date` | all attributes, including `is_exam_week` | Type 1 | A calendar does not change; a wrong flag is corrected in place. |
| `mart.dim_event_type` | `event_type_name`, `is_course_event`, `has_deadline` | Type 1 | A fixed list of three types that we own. A rename is a correction. |

## 2.4 Bus matrix row

| Business process (office) | Fact table | dim_date | dim_term | dim_student | dim_program | dim_college | dim_course | dim_section | Your own dimensions |
|---|---|---|---|---|---|---|---|---|---|
| LMS activity (LMS) | fct_lms_event | X | X | X | X | X | X | | dim_event_type, hour_of_day (column) |

`dim_program` and `dim_college` are reached through `dim_student` (Q1, Q4, the dean policy) and `dim_college`
also through `dim_course` (Q3). `dim_section` is not used: the LMS source has no section column.

## Design decisions and the data behind them

Numbers are from the first extract (`source/01_lms_source.sql`, 135,096 rows).

| # | Decision | Why |
|---|---|---|
| D1 | One row per `event_id`; duplicate deliveries are removed, not loaded | The LMS promises "at least once". The first extract has 600 extra copies, and every copy is identical to its original. |
| D2 | "College" = the **student's** college for Q1, Q4 and row-level security; the **course's** college for Q3 | 44.2% of course events (38,526 of 87,138) are in a course that belongs to another college, such as general-education courses. Logins have no course at all, and the dean policy is about the dean's students. |
| D3 | `student_key` is the student row valid on the event date: `valid_from <= date < valid_to` | `shared.dim_student` is Type 2. Looking up by student id alone would put the 4,503 pre-shift events in the new college. |
| D4 | Unknown students are rejected (reason `unknown_student`), not loaded as `-1` | 40 events from 38 ids (all `S2019...`). See ADR-001. |
| D5 | `course_key = -1` for a LOGIN | A login belongs to no course. `shared.dim_course` already has the `-1 NONE` row. |
| D6 | `term_key` comes from the event date (`shared.dim_date.term_key`) | Logins have no assignment, so the date is the only source for every event. For every submission it matches the assignment's `academic_term`. |
| D7 | `hour_of_day` is a column, not a dimension | It has one attribute (0 to 23). Day of week is already in `dim_date`. A 24-row table would add a join and nothing else. |
| D8 | No `dim_assignment` | No question needs assignment attributes. `assignment_id` and `due_ts` stay on the row. |
| D9 | `event_key` surrogate key, and `event_id` kept as a unique column | The team contract: keys are made by the warehouse, source codes are kept as columns. |
| D10 | No extra indexes in the create script | The Performance Tuner measures the plain table first, then adds the index or partition (rubric 4). |

## Notes for the rest of the group

- **ETL Engineer.** Prototype run of this design on the first extract: 135,096 source rows = 134,416 loaded
  + 80 rejected (15 unknown event types, 25 future-dated events, 40 unknown students) + 600 duplicates removed.
  `event_ts` comes in two formats; `MM/DD/YYYY HH:MI` is month first (in 3,201 rows the second number is over
  12, and `ingested_at` agrees). Run `sql/mart/90_design_checks.sql` after each load: every check must print 0.
- **Performance Tuner.** If you partition the fact by month, PostgreSQL needs the partition column in every
  primary or unique key: use `PRIMARY KEY (event_key, date_key)` and `UNIQUE (event_id, date_key)`.
- **Data Steward.** The dean policy follows `student_key` → `shared.dim_student.program_key` →
  `shared.dim_program.college_key`.
- **Query Analyst.** Late rate = `SUM(is_late)::numeric / COUNT(*)` over SUBMIT rows, or `AVG(is_late)`.

## 2.5 Model critique

We review **Project Group 6 (Library and facilities use)**. **Project Group 4 (Student Accounts)** reviews us. Send them
`star_schema.png` through Canvas Inbox.

**Critique we wrote for Group 6** (one sentence each):

1. Clear: Splitting the mart into a periodic snapshot (one row per facility per open day) and a factless attendance fact (one row per valid gate tap) keeps the daily facility picture apart from individual student visits, and each grain fits in one sentence.

2. Could break: peak_occupancy is not additive, so a ROLLUP or dashboard that SUMs it across days or facilities will give a meaningless total; it needs MAX or AVG, and that rule should be written next to the column.

3. Grain question: If a student taps more than once in the same visit (for example in and out, or a double tap at the gate), do you get several rows with the same visit_id, and do you then count visits with COUNT(*) or COUNT(DISTINCT visit_id)?

4. Dimension question: shared.dim_date already has is_exam_week and is_weekend, so why copy is_exam_week and day_type into dim_visit_context, and which value wins if the two ever disagree?

5. Suggestion: Define "visits" once as your governed metric (for example COUNT(DISTINCT visit_id) in one view over fct_library_attendance) and add a test that fct_facility_day.visits matches it for every facility and day, so your two facts always reconcile.

**Critique we received from Group 4:**

1. *Clear:* Using event_id as a unique identifier for each LMS event, while assigning a warehouse-generated event_key as the surrogate primary key, makes the fact table consistent with the team's key-design convention. Removing duplicate deliveries also ensures that each actual LMS event is counted only once.
2. *Could break:* The hours_late measure is additive, but summing it across students, courses, or terms may produce a misleading result if users interpret it as an average lateness measure. The design should clearly distinguish total hours late from average hours late, especially when comparing groups with different numbers of submissions.
3. *Grain question:* Since the fact table stores one row per event_id, is the LMS guaranteed to generate globally unique event IDs across all event types (LOGIN, VIEW, and SUBMIT)? What happens if two different event types share the same ID?
4. *Dimension question:* Since term_key is already available through dim_date, why is it also stored directly in fct_lms_event? How will the team ensure that the fact's term_key always matches the term associated with its date_key?
5. *Suggestion:* Add a validation check to sql/mart/90_design_checks.sql that compares the fact table's term_key against shared.dim_date.term_key for every loaded event. Also, consider adding a reconciliation process for rejected unknown_student events so that they can be reprocessed once the corresponding student records become available.
