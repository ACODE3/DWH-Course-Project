# LMS activity lineage

```mermaid
flowchart LR

    A1[source/01_lms_source.sql] --> B1[src.lms_events]
    A1 --> B2[src.lms_assignments]
    A2[source/02_lms_changes.sql<br/>run once after baseline] --> B1

    B1 --> C1[stg.stg_lms_events]
    B2 --> C2[stg.stg_lms_assignments]
    C2 --> D1[int.int_lms_assignments]
    C1 --> D2[int.int_lms_events_clean<br/>parse, normalize, deduplicate, conform keys]
    C1 --> R[rej.rej_lms_events<br/>reason and source row]
    B1 --> I[int.int_lms_events_incremental<br/>ingested_at watermark]
    D2 --> F[mart.fct_lms_event]
    I --> F
    E[mart.dim_event_type] --> F
    S1[shared.dim_date and dim_term] --> F
    S2[shared.dim_student<br/>SCD Type 2 lookup on event date] --> F
    S3[shared.dim_course] --> F
    S4[shared.dim_program and dim_college] --> S2
    D1 --> D2

    F --> M[sql/analyst/02_governed_metric.sql]
    M --> G[mart.v_lms_event_count<br/>governed LMS event-count metric]
    G --> Q

    F --> A3[audit.load_runs]
    F --> A4[audit.load_watermark]
    R --> A3
    F --> T[audit.test_results<br/>completeness, validity, uniqueness, freshness]
    T --> V[sql/mart/90_design_checks.sql<br/>run after each load]
    S2 --> RL[security.v_lms_dean_student_scope]
    S4 --> RL
    RL --> RP[RLS policy on mart.fct_lms_event]
```

The initial load copies both source tables into staging. The incremental load selects new rows using
`ingested_at`; the before/after watermarks and reconciliation totals are recorded in `audit.load_runs`,
and the latest incremental watermark is also stored in `audit.load_watermark`. The ETL audit tests are
recorded in `audit.test_results`; the mart design checks are run separately after each load.

The governed metric is `mart.v_lms_event_count`. It exposes the LMS event count and its event, date,
student, college, course and type dimensions in one place for analytical SQL and any optional dashboard.
