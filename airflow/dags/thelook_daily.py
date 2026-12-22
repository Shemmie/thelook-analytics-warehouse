"""Reload the raw tables, then rebuild and test everything on top of them.

If any load or any test fails, the steps after it do not run and the tables
from the previous day stay in place.
"""

from datetime import datetime, timedelta

from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import DAG

PROJECT = "/opt/project"
BIN = "/opt/pipeline/bin"

with DAG(
    dag_id="thelook_daily",
    description="Public data to raw, staging and marts",
    schedule="0 4 * * *",  # 04:00 UTC, after Google's own update at about 03:00
    start_date=datetime(2026, 1, 1),
    catchup=False,  # every run is a full reload, so there is no history to backfill
    max_active_runs=1,
    default_args={
        "retries": 2,
        "retry_delay": timedelta(minutes=2),
        "retry_exponential_backoff": True,
        "execution_timeout": timedelta(minutes=15),
    },
) as dag:
    transform = BashOperator(
        task_id="dbt_build",
        bash_command=f"{BIN}/dbt build --profiles-dir .",
        cwd=f"{PROJECT}/dbt",
    )

    for table in ("users", "products", "orders", "order_items", "events"):
        load = BashOperator(
            task_id=f"load_{table}",
            bash_command=f"{BIN}/python -m python.extract.thelook_loader --table {table}",
            cwd=PROJECT,
        )
        load >> transform
