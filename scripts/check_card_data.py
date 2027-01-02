#!/usr/bin/env python3
"""Check staged card data the way the app does at start, so that a Release build can't ship data it would refuse.

See OfflineAssets.verifyManifest. Runs in the Xcode build with Apple's Python, which is older than the API's.
"""
import hashlib
import json
import sys
from pathlib import Path
from typing import Optional

REQUIRED = {
    "catalog.json", "index.json", "vectors.f32", "unicode.json", "list-mark.json", "details.sqlite", "treatments.json",
}
MODEL = "clip-image-fp32.mlmodelc/"


def digest(path: Path) -> str:
    checksum = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            checksum.update(block)
    return checksum.hexdigest()


def problem(bundle: Path) -> Optional[str]:
    """What is wrong with the card data, or None."""
    try:
        manifest = json.loads((bundle / "manifest.json").read_text())
    except (OSError, ValueError):
        return "manifest.json can't be read"
    missing = sorted(REQUIRED - set(manifest))
    if not any(name.startswith(MODEL) for name in manifest):
        missing.append(MODEL)
    if missing:
        return f"this version of the app also needs {', '.join(missing)}"
    files = {
        path.relative_to(bundle).as_posix() for path in bundle.rglob("*") if path.is_symlink() or path.is_file()
    } - {"manifest.json"}
    if files != set(manifest):
        return f"unexpected or missing files: {', '.join(sorted(files ^ set(manifest)))}"
    for name, checksum in sorted(manifest.items()):
        if (bundle / name).is_symlink() or digest(bundle / name) != checksum:
            return f"{name} has changed"
    return None


if __name__ == "__main__":
    found = problem(Path(sys.argv[1]))
    if found:
        sys.exit(found)
