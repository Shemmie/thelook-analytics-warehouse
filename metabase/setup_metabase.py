"""Create the Metabase connection, questions and dashboard from this folder.

Safe to run again: things that already exist are updated, not duplicated.
Edit the SQL or dashboard.yml here, run `make dashboard`, and Metabase follows.
"""

from __future__ import annotations

import calendar
import os
import re
import sys
import time
from datetime import date, timedelta
from pathlib import Path

import requests
import yaml
from dotenv import load_dotenv

HERE = Path(__file__).resolve().parent
KEY_FILE = HERE.parent / "secrets" / "metabase-sa.json"
DATABASE_NAME = "BigQuery marts"
COLLECTION_NAME = "thelook"
FIRST_YEAR = 2019  # the first orders in the data
# The dropdowns at the top of the dashboard, and what each one offers.
FILTERS = {
    "year": [str(year) for year in range(date.today().year, FIRST_YEAR - 1, -1)],
    "month": list(calendar.month_name)[1:],
}


class Metabase:
    def __init__(self, url: str):
        self.url = url.rstrip("/")
        self.http = requests.Session()

    def call(self, method: str, path: str, body: dict | None = None):
        response = self.http.request(method, f"{self.url}/api/{path}", json=body, timeout=120)
        if not response.ok:
            message = response.text
            # Metabase repeats a rejected password in its answer. Do not print it.
            if body and (password := body.get("password") or body.get("user", {}).get("password")):
                message = message.replace(password, "[hidden]")
            sys.exit(f"{method} /api/{path} failed ({response.status_code}): {message[:500]}")
        return response.json()

    def wait_until_ready(self, seconds: int = 300) -> None:
        print("waiting for Metabase to start")
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            try:
                if self.http.get(f"{self.url}/api/health", timeout=5).ok:
                    return
            except requests.ConnectionError:
                pass
            time.sleep(3)
        sys.exit("Metabase did not start in time. Look at: docker compose logs metabase")

    def sign_in(self, email: str, password: str) -> None:
        """Sign in, creating the admin account first on a fresh install."""
        properties = self.call("GET", "session/properties")
        if properties.get("has-user-setup"):
            session = self.call("POST", "session", {"username": email, "password": password})
        else:
            session = self.call(
                "POST",
                "setup",
                {
                    "token": properties["setup-token"],
                    "user": {"email": email, "password": password, "first_name": "Admin"},
                    "prefs": {"site_name": "thelook"},
                },
            )
        self.http.headers["X-Metabase-Session"] = session["id"]

    def save(self, kind: str, body: dict, existing: dict[str, int]) -> int:
        """Update the item with this name if there is one, otherwise create it."""
        if body["name"] in existing:
            item_id = existing[body["name"]]
            self.call("PUT", f"{kind}/{item_id}", body)
            return item_id
        return self.call("POST", kind, body)["id"]


def by_name(items) -> dict[str, int]:
    rows = items["data"] if isinstance(items, dict) else items
    return {row["name"]: row["id"] for row in rows}


def database_body(project_id: str, marts: str, key: str) -> dict:
    return {
        "name": DATABASE_NAME,
        "engine": "bigquery-cloud-sdk",
        "details": {
            "project-id": project_id,
            "service-account-json": key,
            "dataset-filters-type": "inclusion",
            "dataset-filters-patterns": marts,
        },
        # Do not scan column values in the background: each scan is a query.
        "is_full_sync": False,
        "is_on_demand": False,
    }


def card_body(card: dict, database_id: int, collection_id: int, marts: str) -> dict:
    sql = (HERE / "questions" / f"{card['sql']}.sql").read_text()
    sql = re.sub(r"\bmarts\.", f"{marts}.", sql)
    columns: dict[str, dict] = {}
    for name in card.get("dollars", []):
        columns.setdefault(name, {}).update({"prefix": "$", "decimals": 0})
    for name in card.get("bars", []):
        columns.setdefault(name, {})["show_mini_bar"] = True
    for name, label in card.get("labels", {}).items():
        columns.setdefault(name, {})["column_title"] = label

    settings = {"column_settings": {f'["name","{c}"]': s for c, s in columns.items()}}
    if "x" in card:
        settings |= {
            "graph.dimensions": [card["x"]],
            "graph.metrics": list(card["y"]),
            "graph.x_axis.labels_enabled": False,
            "graph.y_axis.labels_enabled": False,
            "series_settings": {
                name: {"title": label, "color": color, "line.marker_enabled": False}
                for name, (label, color) in card["y"].items()
            },
        }
    if "labels" in card:
        settings["table.columns"] = [{"name": name, "enabled": True} for name in card["labels"]]
    settings |= card.get("settings", {})
    return {
        "name": card["title"],
        "type": "question",
        "display": card["display"],
        "collection_id": collection_id,
        "visualization_settings": settings,
        "dataset_query": {
            "type": "native",
            "database": database_id,
            "native": {
                "query": sql,
                "template-tags": {
                    tag: {"id": tag, "name": tag, "display-name": tag.title(), "type": "text"}
                    for tag in FILTERS
                    if f"{{{{{tag}}}}}" in sql
                },
            },
        },
    }


def dashcard(index: int, card: dict, card_id: int, body: dict) -> dict:
    return {
        "id": -index,  # a negative id means "new"; cards from the last run are replaced
        "card_id": card_id,
        "row": card["at"][0],
        "col": card["at"][1],
        "size_x": card["size"][0],
        "size_y": card["size"][1],
        "visualization_settings": {},
        "parameter_mappings": [
            {
                "parameter_id": tag,
                "card_id": card_id,
                "target": ["variable", ["template-tag", tag]],
            }
            for tag in body["dataset_query"]["native"]["template-tags"]
        ],
    }


def heading(index: int, card: dict) -> dict:
    return {
        "id": -index,
        "card_id": None,
        "row": card["at"][0],
        "col": card["at"][1],
        "size_x": 24,
        "size_y": 1,
        "parameter_mappings": [],
        "visualization_settings": {
            "text": card["heading"],
            "dashcard.background": False,
            "virtual_card": {
                "name": None,
                "display": "heading",
                "visualization_settings": {},
                "dataset_query": {},
                "archived": False,
            },
        },
    }


def main() -> None:
    load_dotenv(HERE.parent / ".env")
    email = os.environ.get("METABASE_ADMIN_EMAIL")
    password = os.environ.get("METABASE_ADMIN_PASSWORD")
    if not email or not password:
        sys.exit("Set METABASE_ADMIN_EMAIL and METABASE_ADMIN_PASSWORD in .env")
    if not KEY_FILE.exists():
        sys.exit("secrets/metabase-sa.json is missing. Run: make gcp-keys")
    marts = os.environ.get("BQ_MARTS_DATASET") or "marts"
    layout = yaml.safe_load((HERE / "dashboard.yml").read_text())

    port = os.environ.get("METABASE_PORT") or "3000"
    mb = Metabase(f"http://localhost:{port}")
    mb.wait_until_ready()
    mb.sign_in(email, password)

    print("connecting to BigQuery")
    body = database_body(os.environ["GCP_PROJECT_ID"], marts, KEY_FILE.read_text())
    database_id = mb.save("database", body, by_name(mb.call("GET", "database")))

    collections = by_name(mb.call("GET", "collection"))
    collection_id = mb.save("collection", {"name": COLLECTION_NAME}, collections)
    items = mb.call("GET", f"collection/{collection_id}/items")["data"]
    cards = {i["name"]: i["id"] for i in items if i["model"] == "card"}
    dashboards = {i["name"]: i["id"] for i in items if i["model"] == "dashboard"}

    dashcards = []
    for index, card in enumerate(layout["cards"], start=1):
        if "heading" in card:
            dashcards.append(heading(index, card))
            continue
        print(f"  {card['title']}")
        body = card_body(card, database_id, collection_id, marts)
        dashcards.append(dashcard(index, card, mb.save("card", body, cards), body))

    body = {"name": layout["name"], "collection_id": collection_id, "width": "full"}
    dashboard_id = mb.save("dashboard", body, dashboards)
    last_month = date.today().replace(day=1) - timedelta(days=1)  # the last finished month
    opens_on = {"year": str(last_month.year), "month": calendar.month_name[last_month.month]}
    parameters = [
        {
            "id": tag,
            "slug": tag,
            "name": tag.title(),
            "type": "string/=",
            "sectionId": "string",
            "isMultiSelect": False,
            "values_query_type": "list",
            "values_source_type": "static-list",
            "values_source_config": {"values": values},
            "default": [opens_on[tag]],
        }
        for tag, values in FILTERS.items()
    ]
    body = {"parameters": parameters, "dashcards": dashcards}
    mb.call("PUT", f"dashboard/{dashboard_id}", body)
    print(f"done: {mb.url}/dashboard/{dashboard_id}")


if __name__ == "__main__":
    main()
