"""Unit tests for configuration loading.

These never touch BigQuery and need no credentials - the environment is
passed in explicitly. That separation is the point: config errors should
surface in a fast test, not at 04:00 in a DAG.
"""

import pytest

from python.utils.config import (
    BYTES_PER_TIB,
    ConfigError,
    human_bytes,
    load_settings,
    usd_for_bytes,
)

BASE_ENV = {
    "GCP_PROJECT_ID": "my-project",
    "BQ_LOCATION": "US",
    "BQ_RAW_DATASET": "raw_thelook",
    "BQ_STAGING_DATASET": "staging",
    "BQ_MARTS_DATASET": "marts",
    "BQ_MAX_BYTES_BILLED": "5368709120",
}


def env(**overrides):
    return {**BASE_ENV, **overrides}


def test_loads_a_complete_environment():
    s = load_settings(env())
    assert s.project_id == "my-project"
    assert s.location == "US"
    assert s.datasets == ("raw_thelook", "staging", "marts")
    assert s.max_bytes_billed == 5 * 1024**3


def test_table_reference_is_fully_qualified():
    s = load_settings(env())
    assert s.table("raw_thelook", "orders") == "my-project.raw_thelook.orders"


def test_service_account_email_is_derived():
    s = load_settings(env(SERVICE_ACCOUNT_NAME="dataeng-sa"))
    assert s.service_account_email == "dataeng-sa@my-project.iam.gserviceaccount.com"


def test_missing_project_id_fails_loudly():
    with pytest.raises(ConfigError, match="GCP_PROJECT_ID"):
        load_settings(env(GCP_PROJECT_ID=""))


def test_placeholder_project_id_is_rejected():
    with pytest.raises(ConfigError, match="placeholder"):
        load_settings(env(GCP_PROJECT_ID="your-gcp-project-id"))


def test_non_us_location_is_rejected():
    """The public source dataset is US-only, so any other location is a
    guaranteed failure later. Fail here instead."""
    with pytest.raises(ConfigError, match="US multi-region"):
        load_settings(env(BQ_LOCATION="EU"))


def test_location_is_case_insensitive():
    assert load_settings(env(BQ_LOCATION="us")).location == "US"


def test_duplicate_dataset_names_are_rejected():
    with pytest.raises(ConfigError, match="three distinct datasets"):
        load_settings(env(BQ_STAGING_DATASET="marts"))


def test_zero_byte_cap_is_rejected():
    with pytest.raises(ConfigError, match="must be positive"):
        load_settings(env(BQ_MAX_BYTES_BILLED="0"))


def test_non_numeric_byte_cap_is_rejected():
    with pytest.raises(ConfigError, match="must be an integer"):
        load_settings(env(BQ_MAX_BYTES_BILLED="5GB"))


def test_empty_credentials_path_means_application_default():
    assert load_settings(env(GOOGLE_APPLICATION_CREDENTIALS="")).credentials_path is None


@pytest.mark.parametrize(
    ("num_bytes", "expected"),
    [(0, "0 B"), (1024, "1.00 KiB"), (1024**2, "1.00 MiB"), (1024**3, "1.00 GiB")],
)
def test_human_bytes(num_bytes, expected):
    assert human_bytes(num_bytes) == expected


def test_one_tib_costs_the_on_demand_rate():
    assert usd_for_bytes(BYTES_PER_TIB) == pytest.approx(6.25)
