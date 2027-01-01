"""Prints the ids and names of existing iPhone simulators for one iOS version, best choice first.

Usage: ios_test_simulators.py <iOS version> <how many at most>
"""

import json
import subprocess
import sys

# The interface tests are known to pass on these. Any other iPhone is used only when these are missing.
PREFERRED = ["iPhone 16", "iPhone 16 Pro", "iPhone 17", "iPhone 17 Pro"]
# A unit test that reads deck names from the screen misreads one on this model.
LAST = "iPhone Air"


def rank(name: str) -> int:
    if name in PREFERRED:
        return PREFERRED.index(name)
    return len(PREFERRED) + (name == LAST)


def main() -> int:
    version, limit = sys.argv[1], int(sys.argv[2])
    listing = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"])
    runtime = "iOS-" + version.replace(".", "-")
    phones = [device for key, devices in json.loads(listing)["devices"].items() if key.endswith("." + runtime)
              for device in devices if device["name"].startswith("iPhone")]
    if not phones:
        print(f"No iPhone simulator for iOS {version}. Add one in Xcode; this script never creates any.",
              file=sys.stderr)
        return 1
    for device in sorted(phones, key=lambda device: rank(device["name"]))[:limit]:
        print(device["udid"], device["name"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
