# Job Postings Analytics with dbt and Databricks

An analytics engineering project that turns a year of scraped data engineering job postings into a tested star schema on Databricks, built and documented with dbt. It answers questions like *which skills are most in demand for a given role* and *what do companies pay*, and it keeps a change history of every posting.

**[Browse the dbt docs site](https://brandon-m-y.github.io/DE_Project_W_DBT_and_DataBricks/)**: every model, column, test and the lineage graph.

> This is version two of this project. Version one is at [Brandon-m-Y/DE-Project-dbt-and-DataBricks-](https://github.com/Brandon-m-Y/DE-Project-dbt-and-DataBricks-).

## At a glance

| | |
| --- | --- |
| Data | 12 months of job postings (July 2025 to June 2026): 491,140 unique jobs and 3.3 million job-to-skill pairs |
| Platform | Databricks SQL warehouse, Unity Catalog with separate `raw`, `dev` and `prod` catalogs |
| Transformation | dbt (Fusion engine, dbt 2.0), SQL and Jinja |
| Orchestration | Databricks Job: a Python notebook loads the raw data, then a dbt task builds the project |
| Python tooling | Python 3.13, [uv](https://docs.astral.sh/uv/) |

## Architecture

```mermaid
flowchart LR
    GH[GitHub release<br/>parquet files] -->|load_raw.py| RAW[(raw.jobs<br/>bronze tables)]
    RAW --> STG[staging<br/>clean + parse]
    STG --> INT[intermediate<br/>re-grain]
    STG --> FCT[fct_job_postings]
    SEED[skill_categories<br/>seed] --> DIMS[dim_skill]
    INT --> DIMS
    FCT --> DIMC[dim_company]
    FCT --> BR[bridge_job_skills]
    STG --> BR
    STG --> SNAP[job_postings_snapshot<br/>change history]
```

1. **Extract and load.** [scripts/load_raw.py](scripts/load_raw.py) is a Databricks notebook that downloads the course dataset straight into a Unity Catalog Volume and lands it as the bronze tables `raw.jobs.raw_job_postings` and `raw.jobs.raw_job_skills`. It is safe to rerun: files already in the Volume are skipped.
2. **Transform.** dbt builds the models below into the `dev` or `prod` catalog. Both catalogs read from the same `raw` catalog.

## dbt models

| Layer | Model | Materialization | What it does |
| --- | --- | --- | --- |
| Staging | `stg_job_postings` | view | Cleans the raw postings and parses free-text salaries such as `€90K–€120K a year` into `salary_min`, `salary_max`, `salary_avg`, `salary_period` and `salary_currency` |
| Staging | `stg_job_skills` | view | Cleans the job-to-skill pairs |
| Staging | `stg_job_postings_current` | ephemeral | Latest version of each posting as of a date (the `as_of` var); the input to the snapshot |
| Intermediate | `int_skill_observations` | view | Counts how many postings mention each skill |
| Marts | `fct_job_postings` | incremental (merge on `job_id`) | One row per job posting; the latest scrape wins |
| Marts | `dim_company` | view | One row per company, with posting count and average USD yearly salary |
| Marts | `dim_skill` | view | One row per skill, with category from the `skill_categories` seed (1,422 skills) |
| Marts | `bridge_job_skills` | view | Many-to-many link between postings and skills |

Salary parsing lives in one macro, [macros/parse_salary.sql](analytics/macros/parse_salary.sql), so the minimum and maximum use the same logic.

### Snapshot

`job_postings_snapshot` uses dbt's `check` strategy to record a new version of a posting whenever its title, company, location, platform, schedule, remote flag or salary text changes. [scripts/backfill_job_postings_snapshot.sql](scripts/backfill_job_postings_snapshot.sql) rebuilds a year of daily history in one query, so the snapshot starts with full history instead of only the current state. After the backfill, regular `dbt snapshot` runs continue where it leaves off.

### Tests

- **Generic tests** in the model YAML files: `unique`, `not_null`, `accepted_values`, `relationships`, and a custom `non_negative` test for salaries.
- **Singular test** `assert_salaries_sane` flags USD yearly salaries of a million or more (warning only).
- **Unit test** `test_parse_salary_shape` checks salary parsing on a range, a single value and a missing salary.

### Analysis

[analyses/in_demand_skills.sql](analytics/analyses/in_demand_skills.sql) ranks skills by the share of postings that mention them, optionally for one role:

```bash
dbt compile --select in_demand_skills --vars '{job_title: Data Engineer}'
```

## Project structure

```
.
├── analytics/                  # dbt project
│   ├── analyses/               # ad hoc analysis queries
│   ├── macros/                 # parse_salary, generate_schema_name
│   ├── models/
│   │   ├── staging/
│   │   ├── intermediate/
│   │   └── marts/
│   ├── seeds/                  # skill_categories.csv
│   ├── snapshots/              # job_postings_snapshot
│   ├── tests/                  # singular tests; generic/ holds custom generic tests
│   └── dbt_project.yml
├── docs/                       # generated dbt docs site (GitHub Pages)
├── scripts/
│   ├── load_raw.py             # Databricks notebook: extract and load
│   └── backfill_job_postings_snapshot.sql
├── pyproject.toml
└── uv.lock
```

## Getting started

### 1. Install dependencies

```bash
uv sync
```

### 2. Load the raw data

In Databricks, import [scripts/load_raw.py](scripts/load_raw.py) as a notebook and run it. It creates the `raw` catalog, the `raw.jobs` schema and the two bronze tables.

### 3. Configure the Databricks connection

dbt reads connection details from `~/.dbt/profiles.yml`, which lives outside this repository so credentials are never committed. Add a profile named `databricks`:

```yaml
databricks:
  target: dev
  outputs:
    dev:
      type: databricks
      catalog: dev
      schema: default
      host: <your-workspace>.cloud.databricks.com
      http_path: /sql/1.0/warehouses/<warehouse-id>
      token: "{{ env_var('DATABRICKS_TOKEN') }}"
      threads: 4
    prod:
      type: databricks
      catalog: prod
      schema: default
      host: <your-workspace>.cloud.databricks.com
      http_path: /sql/1.0/warehouses/<warehouse-id>
      token: "{{ env_var('DATABRICKS_TOKEN') }}"
      threads: 4
```

Then set your access token as an environment variable:

```bash
export DATABRICKS_TOKEN=<your-personal-access-token>
```

### 4. Build

```bash
cd analytics
uv run dbt debug        # check the connection
uv run dbt build        # seeds, models, snapshot and tests against dev
```

Add `--target prod` to build into the `prod` catalog.

## Environments

| Catalog | Purpose |
| --- | --- |
| `raw` | Bronze tables written by `load_raw.py`; read by both dev and prod |
| `dev` | Development and testing (`dev` target) |
| `prod` | Production tables (`prod` target), built by the Databricks Job |

Within `dev` and `prod`, models land in the `staging`, `intermediate`, `marts`, `snapshots` and `seeds` schemas.

## Data source

The dataset comes from the [dbt Analytics Engineering Course](https://github.com/lukebarousse/dbt_Analytics_Engineering_Course) by Luke Barousse (release `dataset-v1`).
