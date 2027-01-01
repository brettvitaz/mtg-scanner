"""Tests for the card data check in the iOS Release build."""
import hashlib
import json
import runpy
from pathlib import Path

import pytest

SCRIPT = runpy.run_path(str(Path(__file__).resolve().parents[3] / "scripts/check_card_data.py"))
problem = SCRIPT["problem"]


@pytest.fixture
def bundle(tmp_path: Path) -> Path:
    for name in [*SCRIPT["REQUIRED"], SCRIPT["MODEL"] + "model.mil"]:
        (tmp_path / name).parent.mkdir(exist_ok=True)
        (tmp_path / name).write_text(name)
    write_manifest(tmp_path)
    return tmp_path


def write_manifest(bundle: Path) -> None:
    files = [path for path in bundle.rglob("*") if path.is_file() and path.name != "manifest.json"]
    entries = {
        path.relative_to(bundle).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest() for path in files
    }
    (bundle / "manifest.json").write_text(json.dumps(entries))


def test_staged_data_passes(bundle: Path) -> None:
    assert problem(bundle) is None


def test_an_extra_file_is_named(bundle: Path) -> None:
    (bundle / ".DS_Store").write_text("")
    assert ".DS_Store" in problem(bundle)


def test_a_missing_file_is_named(bundle: Path) -> None:
    (bundle / "index.json").unlink()
    assert "index.json" in problem(bundle)


def test_a_changed_file_is_named(bundle: Path) -> None:
    (bundle / "catalog.json").write_text("changed")
    assert problem(bundle) == "catalog.json has changed"


def test_data_from_an_older_version_is_refused(bundle: Path) -> None:
    (bundle / "list-mark.json").unlink()
    write_manifest(bundle)
    assert "list-mark.json" in problem(bundle)


def test_an_unreadable_manifest_is_refused(bundle: Path) -> None:
    (bundle / "manifest.json").write_text("{")
    assert "manifest.json" in problem(bundle)
