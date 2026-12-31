"""Prints how many iOS tests ran on each iOS version, and fails when a version ran fewer or any test failed."""

import json
import subprocess
import sys
from pathlib import Path


def main() -> int:
    folder, versions = Path(sys.argv[1]), sys.argv[2:]
    totals = {}
    failures = []
    for version in versions:
        total = passed = skipped = 0
        for bundle in sorted(folder.glob(f"*-{version}.xcresult")):
            command = ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(bundle)]
            summary = json.loads(subprocess.check_output(command))
            total += summary["totalTestCount"]
            passed += summary["passedTests"]
            skipped += summary["skippedTests"]
            failures += [f"iOS {version}: {f['testIdentifierString']}: {f['failureText']}"
                         for f in summary["testFailures"]]
            seconds = summary["finishTime"] - summary["startTime"]
            print(f"  {bundle.stem}: {summary['totalTestCount']} tests, {seconds:.0f}s")
        totals[version] = total
        print(f"iOS {version}: {total} tests, {passed} passed, {skipped} skipped")
    for failure in failures:
        print(f"FAILED {failure}")
    if len(set(totals.values())) != 1:
        print("The iOS versions ran different numbers of tests")
        return 1
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
