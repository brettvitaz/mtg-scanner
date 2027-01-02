"""Checks when `make ios-test` leaves out the slow photo tests."""

import importlib.util
import subprocess
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[3] / "scripts" / "ios_photo_tests.py"
SPEC = importlib.util.spec_from_file_location("ios_photo_tests", SCRIPT)
assert SPEC and SPEC.loader
photo = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(photo)

SKIPPED = ["-skip-testing:MTGScannerKitTests/BinderTests"]
CROPPING = f"{photo.KIT}/Sources/MTGScannerKit/Services/CardCropService.swift"
OTHER = f"{photo.KIT}/Sources/MTGScannerKit/Services/CSVParser.swift"


def write(repository: Path, name: str, text: str = "changed") -> None:
    (repository / name).parent.mkdir(parents=True, exist_ok=True)
    (repository / name).write_text(text)


def commit(repository: Path) -> None:
    photo.git(repository, "add", "-A")
    author = ("-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false")
    photo.git(repository, *author, "commit", "-qm", "change")


@pytest.fixture
def repository(tmp_path: Path) -> Path:
    """A branch that has just left main."""
    photo.git(tmp_path, "init", "-q")
    write(tmp_path, CROPPING, "original\n")
    write(tmp_path, OTHER, "original\n")
    write(tmp_path, f"{photo.TESTS}/BinderTests.swift", "final class BinderTests: MultiCardCropTestCase {\n}\n")
    write(tmp_path, f"{photo.TESTS}/CSVTests.swift", "final class CSVTests: XCTestCase {\n}\n")
    commit(tmp_path)
    photo.git(tmp_path, "update-ref", "refs/remotes/origin/main", "HEAD")
    return tmp_path


def test_skips_photo_tests_without_a_change_to_cropping(repository: Path) -> None:
    assert photo.options(repository) == SKIPPED
    write(repository, OTHER)
    assert photo.options(repository) == SKIPPED
    commit(repository)
    assert photo.options(repository) == SKIPPED


@pytest.mark.parametrize("name", [
    CROPPING,
    f"{photo.KIT}/Sources/MTGScannerKit/Features/CardDetection/Detection/New.swift",
    f"{photo.TESTS}/BinderTests.swift",
    f"{photo.TESTS}/CropEvaluationFixtures/table-scan-2/IMG_1973.jpeg",
    f"{photo.TESTS}/DrawnTable.swift",
    "samples/test/new photo.jpg",
])
def test_runs_photo_tests_for_a_change_they_depend_on(repository: Path, name: str) -> None:
    write(repository, name)
    assert photo.options(repository) == [], "not committed"
    commit(repository)
    assert photo.options(repository) == [], "committed"


def test_runs_photo_tests_when_a_file_they_need_is_moved_away(repository: Path) -> None:
    photo.git(repository, "mv", CROPPING, f"{photo.KIT}/Sources/MTGScannerKit/Elsewhere.swift")
    commit(repository)
    assert photo.options(repository) == []


def test_ignores_cropping_changes_that_are_on_main(repository: Path) -> None:
    write(repository, CROPPING)
    commit(repository)
    photo.git(repository, "update-ref", "refs/remotes/origin/main", "HEAD")
    write(repository, OTHER)
    assert photo.options(repository) == SKIPPED


def test_unknown_main_is_an_error_so_that_nothing_is_skipped(repository: Path) -> None:
    photo.git(repository, "update-ref", "-d", "refs/remotes/origin/main")
    with pytest.raises(subprocess.CalledProcessError):
        photo.options(repository)


def test_every_listed_path_exists_and_the_photo_tests_are_found() -> None:
    files = photo.git(photo.REPOSITORY, "ls-files", "-z").split("\0")
    for start in photo.NEEDED_BY_PHOTO_TESTS:
        # A new file isn't known to git before it is added.
        assert any(name.startswith(start) for name in files) or (photo.REPOSITORY / start).exists(), start
    assert {"BinderPageCropTests", "TablePhotoCropTests"} <= set(photo.photo_tests(photo.REPOSITORY))


def make_ios_test(folder: Path, *arguments: str) -> str:
    command = ["make", "-n", "ios-test", "IOS_TEST_SIMULATOR_ID=any", *arguments]
    return subprocess.run(command, cwd=folder, capture_output=True, text=True, check=True).stdout


def test_make_skips_and_says_so_only_when_nothing_else_is_asked_for(repository: Path) -> None:
    for name in ("Makefile", "scripts/ios_photo_tests.py"):
        write(repository, name, (photo.REPOSITORY / name).read_text())
    commit(repository)
    photo.git(repository, "update-ref", "refs/remotes/origin/main", "HEAD")

    plain = make_ios_test(repository)
    assert SKIPPED[0] in plain
    assert plain.count("Photo tests SKIPPED") == 2, "before and after the tests"
    for argument in (
        "IOS_PHOTO_TESTS=1", "IOS_TEST_FILTER=MTGScannerKitTests/BinderTests", "IOS_TEST_SCHEME=MTGScanner",
    ):
        asked = make_ios_test(repository, argument)
        assert "-skip-testing" not in asked and "SKIPPED" not in asked, argument

    write(repository, CROPPING)
    assert "-skip-testing" not in make_ios_test(repository)
