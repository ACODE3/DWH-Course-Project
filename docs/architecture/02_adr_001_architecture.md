# ADR-001: Kimball dimensional mart on the TEDW bus

**Status:** Accepted · **Date:** 2026-12-06 · **Owner:** Data Architect, Project Group 5 (LMS activity)

## Context

UST CICS wants one enterprise warehouse built from six office marts that must join through the same student,
term, college, program, course and date dimensions. These shared (conformed) dimensions and the bus matrix are
already given. Our office's source is one large, append-only table of LMS events (135,096 rows in the first
extract) with known quality problems, plus a later change batch. We have about one week and five people, and
the five business questions are all counts and rates sliced by college, course, time and student.

## Decision

We use the **Kimball** approach: one star schema for our business process, plugged into the enterprise bus
through the conformed dimensions. The fact table `mart.fct_lms_event` is a transaction fact at the grain of one
row per LMS event. It uses the shared dimensions with their keys unchanged and adds one small dimension of our
own, `mart.dim_event_type`. Data moves `src` → `stg` → `int` (cleaned) and `rej` (rejects) → `mart`, following
the team contract.

## Why

- The class architecture already is a Kimball bus: conformed dimensions plus a bus matrix. Our mart joins the
  other five with no extra integration layer.
- A star schema answers our five questions with simple joins and `GROUP BY`, `ROLLUP` and window functions.
- It can be built and tested in the time we have, and every member can explain it.

## Option turned down: Inmon

Inmon builds a normalized (3NF) enterprise warehouse first and the marts from it. All six groups would have to
agree on one normalized model of the whole university before anyone could answer a question, and we would still
need a star on top for the analytical queries. That is two layers of work for no gain here, because the
conformed dimensions already give us the integration that Inmon's central model would provide.

## Data decisions recorded here

- **Unknown student: reject.** An event whose student id is not in `shared.dim_student` goes to the reject table
  with the reason `unknown_student`; it is not loaded with `student_key = -1`. In the first extract this is 40
  events from 38 ids. A `-1` student has no program and no college, so the row would drop out of Q1, Q4 and the
  dean's view anyway, and loading it would hide a data problem the LMS office should fix.
- **College means the student's college** for Q1, Q4 and row-level security. Q3 uses the course's college.
- **The term comes from the event date** (`shared.dim_date.term_key`), not from the assignment.
