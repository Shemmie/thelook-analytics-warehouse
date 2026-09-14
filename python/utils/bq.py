"""BigQuery client and query helpers with cost guardrails built in.

Nothing in this project calls bigquery.Client() directly. Everything goes
through get_client() / run_query() so that maximum_bytes_billed is always
set: a query that would scan more than the configured cap fails with an
error instead of quietly billing for it.
"""

from __future__ import annotations

from dataclasses import dataclass

from google.cloud import bigquery

from python.utils.config import Settings, human_bytes, load_settings, usd_for_bytes


@dataclass(frozen=True)
class DryRunResult:
    bytes_processed: int

    @property
    def human(self) -> str:
        return human_bytes(self.bytes_processed)

    @property
    def usd(self) -> float:
        return usd_for_bytes(self.bytes_processed)

    def __str__(self) -> str:
        return f"{self.human} (~${self.usd:.4f} on demand)"


def get_client(settings: Settings | None = None) -> bigquery.Client:
    """A BigQuery client pinned to the project and location from config.

    Credentials come from GOOGLE_APPLICATION_CREDENTIALS when set, and
    otherwise from Application Default Credentials
    (`gcloud auth application-default login`) - which is the default for
    local development so that no key file has to exist on disk.
    """
    settings = settings or load_settings()
    return bigquery.Client(project=settings.project_id, location=settings.location)


def job_config(
    settings: Settings,
    *,
    dry_run: bool = False,
    **kwargs,
) -> bigquery.QueryJobConfig:
    """Query config that always carries the byte ceiling."""
    return bigquery.QueryJobConfig(
        maximum_bytes_billed=settings.max_bytes_billed,
        dry_run=dry_run,
        use_query_cache=not dry_run,
        **kwargs,
    )


def estimate(sql: str, *, client=None, settings: Settings | None = None) -> DryRunResult:
    """How much would this query scan? Dry runs are free and never execute."""
    settings = settings or load_settings()
    client = client or get_client(settings)
    job = client.query(sql, job_config=job_config(settings, dry_run=True))
    return DryRunResult(bytes_processed=job.total_bytes_processed or 0)


def run_query(
    sql: str,
    *,
    client=None,
    settings: Settings | None = None,
    explain_cost: bool = True,
):
    """Run a query under the byte cap, printing what it cost to scan."""
    settings = settings or load_settings()
    client = client or get_client(settings)
    job = client.query(sql, job_config=job_config(settings))
    result = job.result()
    if explain_cost:
        scanned = job.total_bytes_processed or 0
        billed = job.total_bytes_billed or 0
        print(
            f"scanned {human_bytes(scanned)}, billed {human_bytes(billed)} "
            f"(~${usd_for_bytes(billed):.4f} on demand)"
        )
    return result
