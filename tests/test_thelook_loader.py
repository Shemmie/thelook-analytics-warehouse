"""Unit tests for the loader, using a fake client instead of BigQuery."""

from types import SimpleNamespace

import pytest

from python.extract.thelook_loader import TABLES, LoadError, build_load_sql, load_table
from python.utils.config import load_settings

SETTINGS = load_settings({"GCP_PROJECT_ID": "my-project"})


class FakeClient:
    def __init__(self, source_rows: int, loaded_rows: int):
        self.source_rows = source_rows
        self.loaded_rows = loaded_rows
        self.queries = []

    def query(self, sql, job_config):
        self.queries.append((sql, job_config))
        return SimpleNamespace(result=list, total_bytes_processed=0, total_bytes_billed=0)

    def get_table(self, name):
        is_source = name.startswith("bigquery-public-data.")
        return SimpleNamespace(num_rows=self.source_rows if is_source else self.loaded_rows)


@pytest.mark.parametrize("table", TABLES)
def test_load_replaces_the_raw_table_from_the_public_one(table):
    sql = build_load_sql(table, SETTINGS)
    assert sql.startswith(f"CREATE OR REPLACE TABLE `my-project.raw_thelook.{table}`")
    assert f"FROM `bigquery-public-data.thelook_ecommerce.{table}`" in sql


def test_load_runs_one_query_under_the_byte_cap():
    client = FakeClient(source_rows=10, loaded_rows=10)
    assert load_table("orders", client=client, settings=SETTINGS) == 10
    [(_, job_config)] = client.queries
    assert job_config.maximum_bytes_billed == SETTINGS.max_bytes_billed


@pytest.mark.parametrize(("source_rows", "loaded_rows"), [(10, 9), (0, 0)])
def test_missing_rows_fail_the_load(source_rows, loaded_rows):
    client = FakeClient(source_rows, loaded_rows)
    with pytest.raises(LoadError):
        load_table("orders", client=client, settings=SETTINGS)
