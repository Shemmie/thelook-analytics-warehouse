# thelook Analytics Warehouse

A daily data pipeline for an online shop. It takes free sample data from
Google, cleans it, and shows the results on a dashboard.

![Dashboard: monthly performance, daily revenue, orders by status, new and returning customers](docs/dashboard-sales.png)

```mermaid
flowchart LR
    A[Public data] -->|Python| B[Raw]
    B -->|dbt| C[Staging]
    C -->|dbt| D[Marts]
    D --> E[Metabase dashboard]
```

## Why I built this

I know Metabase from the analyst side: writing SQL and building dashboards. I
made this project to learn the side that feeds it: loading, cleaning and
scheduling the data.

## How it works

| Step | Tool | What happens |
|---|---|---|
| 1. Load | Python | Copies 5 tables into BigQuery |
| 2. Clean | dbt | Fixes country names and prices, removes personal details |
| 3. Model | dbt | Builds the final tables and tests them |
| 4. Schedule | Airflow | Runs steps 1 to 3 every day |
| 5. Show | Metabase | One dashboard with 12 charts, written in SQL, with year and month filters |

Airflow and Metabase run in Docker.

## The final tables

| Table | One row per |
|---|---|
| `dim_users` | customer |
| `dim_products` | product |
| `fct_orders` | order |
| `fct_order_items` | product in an order |
| `fct_sessions` | visit to the shop |
| `agg_daily_revenue` | day |

## More of the dashboard

![Dashboard: top categories, best-selling products, revenue by country, revenue by traffic source, purchase funnel](docs/dashboard-products-customers.png)

The data is made up by Google, so the numbers are not from a real shop.

## Run it

You need Python 3.10–3.13, Docker, the
[gcloud CLI](https://cloud.google.com/sdk/docs/install) and a Google Cloud
project. It fits in the free tier, and billing can stay off.

**1. Install**, then fill in your project ID and a Metabase login in `.env`:

```bash
make setup
```

**2. Build the tables:**

```bash
gcloud auth login
gcloud auth application-default login
make gcp-setup
make load
make transform
```

**3. Start Airflow and Metabase:**

```bash
make gcp-keys
make up
make dashboard
```

Airflow opens at `localhost:8080` and Metabase at `localhost:3000`. Switch on
`thelook_daily` in Airflow to run it every day.

`make help` lists every command.

## Good to know

- **Everything is reloaded each day.** Google regenerates the sample data daily,
  so adding only new rows would mix two versions.
- **Cancelled and returned items count as zero revenue.**
- **If a load or a test fails, the run stops**, and later steps do not run.
