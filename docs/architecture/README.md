# Architecture: LMS activity mart (Data Architect)

What the Data Architect owns, where it is, and which part of the PDF it fills.

| File | What it is | PDF item |
|---|---|---|
| `01_scope_and_questions.md` | Office, scope, the 5 business questions | 1.1 |
| `02_adr_001_architecture.md` | Half-page ADR: Kimball chosen, Inmon turned down, unknown-student decision | 1.2 |
| `03_dimensional_model.md` | Grain, star schema, SCD table, bus matrix row, design decisions, critique | 2.1 to 2.5 |
| `star_schema.png` | The star schema picture, for the PDF and for Group 4 (Student Accounts) | 2.2 |
| `../02_bus_matrix.md` | The class bus matrix with our row filled in | 2.4 |
| `../../sql/mart/01_create_mart_tables.sql` | Creates `mart.dim_event_type` (3 rows) and `mart.fct_lms_event` | used by the load |
| `../../sql/analyst/02_governed_metric.sql` | Creates `mart.v_lms_event_count`, the governed LMS event-count view | 5.3 |
| `../../sql/mart/90_design_checks.sql` | Checks the loaded fact against the design; every number must be 0 | 3.3 |

## Run

From the repo folder, after the shared dimensions and the source are loaded:

```
psql -d tedw -f sql/mart/01_create_mart_tables.sql
```

After the ETL Engineer loads the fact:

```
psql -d tedw -f sql/mart/90_design_checks.sql
```

## Still to do

- [ ] Send `star_schema.png` to Project Group 4 (Student Accounts) through Canvas Inbox.
- [ ] Get Project Group 6's (Library) star schema and write our five-sentence critique in `03_dimensional_model.md`.
- [ ] Paste the critique Project Group 4 (Student Accounts) sends us.
- [ ] Review the ETL Engineer's pull request against this design and run the design checks.
