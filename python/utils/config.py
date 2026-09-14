"""Typed configuration loaded from the environment.

Every knob the pipeline has lives here, so that nothing downstream reads
os.environ directly and no module has to guess a default.
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

from dotenv import load_dotenv

REPO_ROOT = Path(__file__).resolve().parents[2]

# The public dataset this project is built on. It is a US multi-region
# dataset, which is why BQ_LOCATION is pinned below.
PUBLIC_PROJECT = "bigquery-public-data"
PUBLIC_DATASET = "thelook_ecommerce"

# On-demand analysis price, US multi-region, USD per tebibyte scanned.
# Used only to turn dry-run byte counts into a human-readable estimate.
USD_PER_TIB = 6.25
BYTES_PER_TIB = 1024**4


class ConfigError(RuntimeError):
    """Raised when the environment is missing or internally inconsistent."""


@dataclass(frozen=True)
class Settings:
    project_id: str
    location: str
    raw_dataset: str
    staging_dataset: str
    marts_dataset: str
    max_bytes_billed: int
    credentials_path: str | None
    service_account_name: str

    @property
    def datasets(self) -> tuple[str, ...]:
        return (self.raw_dataset, self.staging_dataset, self.marts_dataset)

    def table(self, dataset: str, table: str) -> str:
        """Fully-qualified table reference for this project."""
        return f"{self.project_id}.{dataset}.{table}"

    @property
    def service_account_email(self) -> str:
        return f"{self.service_account_name}@{self.project_id}.iam.gserviceaccount.com"


def _require(env: dict[str, str], key: str) -> str:
    value = (env.get(key) or "").strip()
    if not value:
        raise ConfigError(
            f"{key} is not set. Copy .env.example to .env and fill it in, "
            f"or export {key} in your shell."
        )
    return value


def load_settings(env: dict[str, str] | None = None, *, use_dotenv: bool = True) -> Settings:
    """Build Settings from a mapping, defaulting to the process environment.

    Passing `env` explicitly is what makes this testable without a real .env
    file or any GCP credentials on the machine.
    """
    if env is None:
        if use_dotenv:
            load_dotenv(REPO_ROOT / ".env")
        env = dict(os.environ)

    project_id = _require(env, "GCP_PROJECT_ID")
    if project_id == "your-gcp-project-id":
        raise ConfigError("GCP_PROJECT_ID is still the placeholder from .env.example.")

    location = (env.get("BQ_LOCATION") or "US").strip().upper()
    if location != "US":
        raise ConfigError(
            f"BQ_LOCATION is {location!r}, but {PUBLIC_PROJECT}.{PUBLIC_DATASET} is a US "
            "multi-region dataset and BigQuery cannot query across locations. "
            "Use US, or the whole pipeline fails at the first load."
        )

    raw = (env.get("BQ_RAW_DATASET") or "raw_thelook").strip()
    staging = (env.get("BQ_STAGING_DATASET") or "staging").strip()
    marts = (env.get("BQ_MARTS_DATASET") or "marts").strip()
    if len({raw, staging, marts}) != 3:
        raise ConfigError(
            "raw, staging and marts must be three distinct datasets; "
            f"got {raw!r}, {staging!r}, {marts!r}."
        )

    raw_cap = (env.get("BQ_MAX_BYTES_BILLED") or "").strip()
    try:
        max_bytes_billed = int(raw_cap) if raw_cap else 5 * 1024**3
    except ValueError as exc:
        raise ConfigError(f"BQ_MAX_BYTES_BILLED must be an integer, got {raw_cap!r}.") from exc
    if max_bytes_billed <= 0:
        raise ConfigError(
            "BQ_MAX_BYTES_BILLED must be positive. Removing the cap is how a "
            "runaway query turns into a bill."
        )

    credentials_path = (env.get("GOOGLE_APPLICATION_CREDENTIALS") or "").strip() or None

    return Settings(
        project_id=project_id,
        location=location,
        raw_dataset=raw,
        staging_dataset=staging,
        marts_dataset=marts,
        max_bytes_billed=max_bytes_billed,
        credentials_path=credentials_path,
        service_account_name=(env.get("SERVICE_ACCOUNT_NAME") or "dataeng-sa").strip(),
    )


def usd_for_bytes(num_bytes: int) -> float:
    """On-demand cost of scanning `num_bytes`, ignoring the monthly free tier."""
    return num_bytes / BYTES_PER_TIB * USD_PER_TIB


def human_bytes(num_bytes: int) -> str:
    step = 1024.0
    size = float(num_bytes)
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if size < step or unit == "TiB":
            return f"{size:.2f} {unit}" if unit != "B" else f"{int(size)} B"
        size /= step
    return f"{size:.2f} TiB"
