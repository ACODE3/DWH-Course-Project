# 1.1 Office, scope and business questions

**Office:** LMS activity (logins, views, submissions) · **Group:** Project Group 6 · **Owner:** Data Architect

## Scope

The LMS activity mart records every login, page view and assignment submission that students make in the
university LMS during terms 2025-1 and 2025-2, one row per event. It answers how much and when students use
the LMS, broken down by college, course, term, day and hour, and how often and how late they submit their work.
It joins the rest of TEDW through the shared student, program, college, course, term and date dimensions, so its
numbers can be compared with the other five offices.

**Out of scope:** section-level analysis (the LMS source has no section column), grades (Grades office), and
events with an unknown type, a future date or an unknown student, which are rejected with a reason.

## Business questions

We keep the five questions from the README.

| # | Question | Fact columns and dimensions used | SQL feature |
|---|---|---|---|
| Q1 | How many events of each type happen per college and per month, with a subtotal at each level and a grand total? | `event_count` · `dim_event_type`, `dim_date.year_month`, student → program → `dim_college` | `ROLLUP`, totals checked |
| Q2 | When is the LMS busiest? Events per hour of the day and per day of the week. | `event_count` · `hour_of_day`, `dim_date.day_name` | `GROUP BY`, optional `CUBE` |
| Q3 | What is the late-submission rate of each course? Rank the courses within each college. | `is_late`, `event_count` · `dim_course`, course → `dim_college` | window function `RANK() OVER (PARTITION BY college ...)` |
| Q4 | Which students submit late most often, and are they also the ones who log in least? | `is_late`, `event_count` · `dim_student`, `dim_event_type` | window function `NTILE` or `RANK` |
| Q5 | What is the 7-day moving average of daily logins, and does it rise before exam weeks? | `event_count` · `dim_date.full_date`, `dim_date.is_exam_week` | window function `AVG() OVER (ROWS 6 PRECEDING)` |

"College" means the **student's** college (student → program → college) in Q1, Q4 and the dean's row-level
security. Q3 ranks **courses**, so it uses the course's own college. See decision D2 in
`03_dimensional_model.md`.
