# Source data dictionary: LMS activity (logins, views, submissions)

Everything in schema `src` is text, exactly as the extract arrived. An empty value arrives as `NULL`.
The office's rules below say what **valid** data looks like. Not every row follows them. Finding the rows that do not is part of your first load.

For each problem you find, decide: can a rule fix it safely (**fix**), or not (**reject**)? A row that cannot be fixed by a rule goes to your reject table with a reason. Do not guess a value.

## src.lms_events: one row per event

| Column | Meaning | Office's rule |
|---|---|---|
| `event_id` | the LMS id of the event | after cleaning, one row per id |
| `student_id` | who | class standard after cleaning: trimmed, upper case, `S` + 7 digits |
| `course_code` | which course | empty for a `LOGIN` |
| `event_type` | `LOGIN`, `VIEW` or `SUBMIT` | only these three, in any letter case |
| `event_ts` | when it happened | exported in more than one format. An event dated in the future is a clock error |
| `assignment_id, due_ts` | for a `SUBMIT`: which assignment and its deadline | a submission is late when `event_ts` is after `due_ts` |
| `ingested_at` | when the row reached the LMS database | always `YYYY-MM-DD HH:MM:SS`. The mobile app can send an event hours or days after it happened |

## src.lms_assignments: one row per assignment

| Column | Meaning | Office's rule |
|---|---|---|
| `assignment_id, course_code, academic_term, title, due_ts` | the assignment and its deadline | clean |

## More rules

- The LMS promises each event **at least once**, not exactly once. The same event can arrive two times.
- An event with an unknown type or a date in the future cannot be fixed by a rule. Reject it with a reason.
- An event whose student is not in `shared.dim_student` cannot be fixed by a rule. Reject it, or load it with `student_key = -1`. Choose one and write it in your ADR.
- **Freshness:** the newest event must be within 2 days of the load date. Load date: **2026-05-10**.
- This source is large. The rows are in `source/csv/` and the SQL files load them with `\copy`, so run `psql` from inside the pack folder.

## Keys from the shared dimensions

- `student_key`: find the row of `shared.dim_student` for the student id **and** the day: `valid_from` ≤ day < `valid_to`. A student who shifted program has two rows.
- `date_key` is the date as a number (`20260317`). `term_key` is the term as a number (`20251`). `-1` means none.
- `course_key` and `section_key` come from `shared.dim_course` and `shared.dim_section`. `-1` means none.
