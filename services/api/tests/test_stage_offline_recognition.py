"""Checks which printings the offline card data marks as carrying the foil star."""

import importlib.util
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[3] / "scripts" / "stage-offline-recognition.py"
SPEC = importlib.util.spec_from_file_location("stage_offline_recognition", SCRIPT)
assert SPEC and SPEC.loader
stage = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(stage)

PROMO = {
    "id": "24e1fbc9-a891-401a-99f6-0173ca7b45ad", "name": "Terror", "set": "fnm", "collector_number": "2",
    "artist": "Ron Spencer", "released_at": "2000-03-01", "promo": True, "set_type": "promo", "layout": "normal",
    "oversized": False, "finishes": ["foil"], "frame": "1997",
}
SILENT_SPECTER = "28a3f78c-f7c1-4257-95cc-09d10022abba"


@pytest.mark.parametrize(("change", "expected"), [
    ({}, True),
    ({"finishes": ["nonfoil", "foil"]}, True),
    ({"finishes": ["nonfoil"]}, False),
    ({"frame": "2003", "released_at": "2003-07-28"}, False),
    ({"released_at": "1998-09-26"}, False),
    ({"id": SILENT_SPECTER}, False),
])
def test_foil_star_needs_an_old_frame_foil_that_shows_it(change: dict, expected: bool) -> None:
    card = PROMO | change
    assert stage.has_foil_star(card) is expected
    assert stage.catalog_row(card).get("foil_star", False) is expected


@pytest.mark.parametrize(("change", "expected"), [
    ({"set": "tsb", "released_at": "2006-10-06", "finishes": ["nonfoil", "foil"]}, True),
    ({"set": "dmr", "released_at": "2023-01-13", "finishes": ["nonfoil", "foil"]}, True),
    ({"released_at": "1998-09-26"}, True),
    ({"released_at": "2006-10-06", "finishes": ["nonfoil"]}, False),
    ({"frame": "2015", "released_at": "2023-01-13"}, False),
    ({"id": SILENT_SPECTER}, False),
    ({}, False),
])
def test_old_frame_foils_from_other_years_may_have_the_star(change: dict, expected: bool) -> None:
    row = stage.catalog_row(PROMO | change)
    assert row.get("may_have_foil_star", False) is expected
