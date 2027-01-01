"""Stops a test run when a filter names a test that does not exist. xcodebuild itself runs nothing and reports success.

Usage: check_ios_test_filter.py [<target>[/<class>[/<test>]] ...]
"""

from __future__ import annotations  # macOS includes Python 3.9

import re
import sys
from pathlib import Path

IOS = Path(__file__).resolve().parents[1] / "apps" / "ios"
TARGETS = {
    "MTGScannerKitTests": IOS / "MTGScannerKit" / "Tests" / "MTGScannerKitTests",
    "MTGScannerTests": IOS / "MTGScannerTests",
    "MTGScannerUITests": IOS / "MTGScannerUITests",
}
TYPE = re.compile(r"^(\s*)(?:(?:@\w+|public|open|final|private|fileprivate)\s+)*(class|extension)\s+(\w+)(?:\s*:\s*(\w+))?")
TEST = re.compile(r"^(\s+)(?:(?:@\w+|public|override|final)\s+)*func\s+(test\w*)\s*\(")


def read_tests(folder: Path) -> dict[str, set[str]]:
    """Every class in the folder with its tests, including those from a shared parent class and from extensions."""
    parents: dict[str, str] = {}
    tests: dict[str, set[str]] = {}
    for file in folder.rglob("*.swift"):
        # The types around the current line, outermost first. Indentation shows where a type ends.
        around: list[tuple[int, str]] = []
        for line in file.read_text(encoding="utf-8").splitlines():
            found = TYPE.match(line) or TEST.match(line)
            if not found:
                continue
            indent = len(found[1])
            around = [outer for outer in around if outer[0] < indent]
            if found.re is TEST:
                if around:
                    tests.setdefault(around[-1][1], set()).add(found[2])
                continue
            _, kind, name, parent = found.groups()
            around.append((indent, name))
            if kind == "class":
                parents[name] = parent or ""

    def with_parents(name: str) -> set[str]:
        return tests.get(name, set()) | (with_parents(parents[name]) if name in parents else set())

    return {name: with_parents(name) for name in parents}


def problem(name: str) -> str | None:
    target, *rest = name.split("/")
    if target not in TARGETS:
        return f"start with one of {', '.join(f'{known}/' for known in TARGETS)}"
    if not rest:
        return None
    classes = read_tests(TARGETS[target])
    if not classes.get(rest[0]):
        return f"{target} has no test class {rest[0]}"
    if len(rest) > 1 and rest[1].removesuffix("()") not in classes[rest[0]]:
        return f"{rest[0]} has no test {rest[1]}"
    return "too many parts" if len(rest) > 2 else None


def main(names: list[str]) -> int:
    problems = [(name, reason) for name in names if (reason := problem(name))]
    for name, reason in problems:
        print(f"Cannot run {name}: {reason}", file=sys.stderr)
    if problems:
        print("Separate several tests with spaces.", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
