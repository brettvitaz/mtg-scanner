"""Prints the xcodebuild options that leave out the photo tests, or nothing when they have to run.

The photo tests run the card model on whole photos and take longer than all other unit tests together. Only card
detection and cropping can break them, so they run when something they depend on differs from main. That includes
changes that aren't committed yet. When in doubt they run.
"""

from __future__ import annotations  # macOS includes Python 3.9

import re
import subprocess
import sys
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parents[1]
KIT = "apps/ios/MTGScannerKit"
TESTS = f"{KIT}/Tests/MTGScannerKitTests"
SHARED_CASE = "MultiCardCropTestCase"
# A path that ends in "/" stands for everything in that folder. Otherwise, it is the start of a file's path.
NEEDED_BY_PHOTO_TESTS = (
    f"{KIT}/Package.swift",
    f"{KIT}/Sources/MTGScannerKit/Features/CardDetection/Detection/",
    f"{KIT}/Sources/MTGScannerKit/Services/CardBackCheck",
    f"{KIT}/Sources/MTGScannerKit/Services/CardCrop",
    f"{KIT}/Sources/MTGScannerKit/Services/Crop",
    f"{KIT}/Sources/MTGScannerKit/Services/TurnedPhoto",
    f"{KIT}/.swiftpm/",
    "apps/ios/MTGScanner.xcworkspace/",
    "apps/ios/MTGScanner/Support/MTGCardDetector.mlpackage/",
    "samples/test/",
    "scripts/card-model-server/",
    "scripts/ios_photo_tests.py",
    "scripts/with-card-model.sh",
)
PHOTO_CLASS = re.compile(rf"^(?:final )?class (\w+): {SHARED_CASE}\b", re.MULTILINE)


def photo_tests(repository: Path) -> dict[str, str]:
    """Each photo test class with the path of its file."""
    found = {}
    for file in sorted((repository / TESTS).rglob("*.swift")):
        for name in PHOTO_CLASS.findall(file.read_text(encoding="utf-8")):
            found[name] = file.relative_to(repository).as_posix()
    return found


def git(repository: Path, *arguments: str) -> str:
    command = ["git", "-C", str(repository), *arguments]
    return subprocess.run(command, capture_output=True, text=True, check=True).stdout


def changed_files(repository: Path) -> list[str]:
    """Every file that differs from where this branch left main. A renamed file counts under both names."""
    start = git(repository, "merge-base", "HEAD", "origin/main").strip()
    changed = git(repository, "diff", "--name-only", "--no-renames", "-z", start)
    new = git(repository, "ls-files", "--others", "--exclude-standard", "--full-name", "-z")
    return [name for name in (changed + new).split("\0") if name]


def is_shared_by_tests(name: str) -> bool:
    """Helpers and sample pictures in the test folder. Any of them may be used by a photo test."""
    return name.startswith(f"{TESTS}/") and not name.endswith("Tests.swift")


def options(repository: Path) -> list[str]:
    tests = photo_tests(repository)
    needed = (*NEEDED_BY_PHOTO_TESTS, *tests.values())
    if any(name.startswith(needed) or is_shared_by_tests(name) for name in changed_files(repository)):
        return []
    return [f"-skip-testing:MTGScannerKitTests/{name}" for name in tests]


if __name__ == "__main__":
    try:
        print(" ".join(options(REPOSITORY)))
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"Running the photo tests, because the changes since main are unknown: {error}", file=sys.stderr)
