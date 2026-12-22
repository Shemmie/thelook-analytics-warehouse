"""Check the dashboard files without starting Metabase."""

import re
from pathlib import Path

import yaml

METABASE = Path(__file__).resolve().parents[1] / "metabase"
ITEMS = yaml.safe_load((METABASE / "dashboard.yml").read_text())["cards"]
CARDS = [item for item in ITEMS if "sql" in item]


def test_every_card_has_a_sql_file_and_every_sql_file_a_card():
    files = {path.stem for path in (METABASE / "questions").glob("*.sql")}
    assert files == {card["sql"] for card in CARDS}


def test_cards_fit_the_grid_without_overlapping():
    taken = set()
    for card in ITEMS:
        (row, col), (width, height) = card["at"], card.get("size", (24, 1))
        cells = {(r, c) for r in range(row, row + height) for c in range(col, col + width)}
        assert col + width <= 24, card
        assert not cells & taken, card
        taken |= cells


def test_every_chart_follows_the_year_filter():
    for path in (METABASE / "questions").glob("*.sql"):
        tags = set(re.findall(r"{{(\w+)}}", path.read_text()))
        assert "year" in tags and tags <= {"year", "month"}, path.name
