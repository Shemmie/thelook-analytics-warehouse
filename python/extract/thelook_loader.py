"""Copy the public thelook_ecommerce tables into the raw dataset.

Every run is a full reload. Google regenerates the public dataset every day,
so an incremental load would mix rows from different generations: order 42
today is not necessarily order 42 yesterday. The five tables are about 400 MiB
together, so reloading them daily stays well inside the free tier.

CREATE OR REPLACE TABLE is atomic. Running this twice gives the same result as
running it once, and a failed run leaves the previous table in place.

    python -m python.extract.thelook_loader                  # all tables
    python -m python.extract.thelook_loader --table orders   # one table
    python -m python.extract.thelook_loader --dry-run        # estimate only
"""

from __future__ import annotations

import argparse

from python.utils.bq import estimate, get_client, run_query
from python.utils.config import PUBLIC_DATASET, PUBLIC_PROJECT, Settings, load_settings

TABLES = ("users", "products", "orders", "order_items", "events")


class LoadError(RuntimeError):
    """Raised when a loaded table does not match its source."""


def source_table(table: str) -> str:
    return f"{PUBLIC_PROJECT}.{PUBLIC_DATASET}.{table}"


def build_load_sql(table: str, settings: Settings) -> str:
    return (
        f"CREATE OR REPLACE TABLE `{settings.table(settings.raw_dataset, table)}` AS\n"
        "SELECT *, CURRENT_TIMESTAMP() AS _loaded_at\n"
        f"FROM `{source_table(table)}`"
    )


def load_table(table: str, *, client, settings: Settings) -> int:
    """Load one table and check that every source row arrived."""
    print(f"loading {table}")
    run_query(build_load_sql(table, settings), client=client, settings=settings)

    # Row counts come from table metadata, which is free to read.
    expected = client.get_table(source_table(table)).num_rows
    loaded = client.get_table(settings.table(settings.raw_dataset, table)).num_rows
    if not loaded or loaded != expected:
        raise LoadError(f"{table}: source has {expected} rows but {loaded} were loaded")
    print(f"  {loaded:,} rows")
    return loaded


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description="Load thelook_ecommerce into the raw dataset")
    parser.add_argument("--table", choices=TABLES, action="append", help="default: all tables")
    parser.add_argument("--dry-run", action="store_true", help="print the bytes each load scans")
    args = parser.parse_args(argv)

    settings = load_settings()
    client = get_client(settings)
    for table in args.table or TABLES:
        if args.dry_run:
            sql = build_load_sql(table, settings)
            print(f"{table}: {estimate(sql, client=client, settings=settings)}")
        else:
            load_table(table, client=client, settings=settings)


if __name__ == "__main__":
    main()
