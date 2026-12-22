# thelook Analytics Warehouse

## Why I built this

During my internship I saw the data analysts using Metabase to explore and
visualise data. I never saw the side that feeds it — where the tables come
from, who cleans them, how they get there every morning.

So I'm building that side. This project takes a public e-commerce dataset
from BigQuery, cleans and models it into a proper warehouse, schedules the
whole thing, and serves it to Metabase. It's how I'm learning data
engineering.

## What it does

```
bigquery-public-data.thelook_ecommerce     Google's public e-commerce dataset
              │
              ▼
        raw_thelook        raw copies, straight from the source
              │
              ▼
          staging          cleaned and typed, personal details removed
              │
              ▼
           marts           dimensions, facts and BI tables
              │
              ▼
          Metabase         dashboards
```

**Stack:** BigQuery · dbt · Airflow · Metabase · Python · Docker

## Progress

Built in 8 milestones, one at a time. Still in progress.

| # | Milestone | Status |
|---|-----------|--------|
| 1 | Project setup: BigQuery datasets, access, cost guardrails | done |
| 2 | Load the public data into the raw layer | done |
| 3 | dbt project and the staging layer | done |
| 4 | Marts: dimensions and facts | done |
| 5 | Data quality tests and CI | done |
| 6 | Airflow orchestration | done |
| 7 | Metabase dashboards | done |
| 8 | Documentation and release | in progress |
