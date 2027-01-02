#!/usr/bin/env python3
"""Stage pinned local debug inputs; never copy scan fixtures or download files."""
import argparse
import hashlib
import json
import plistlib
import shutil
import sqlite3
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUN = "integrated-native-clean20-20261119"
CODEC = "jpeg-shared-20261117"
UPSTREAM = f"{CODEC}/libjpeg-turbo-3.2.1"
MODEL = "coreml-conversion-20261116/clip-image-fp32.mlpackage"
CATALOG = "unseen-eval-20261230"
COPIED = {
    "vectors.f32": f"{CATALOG}/refs.f32",
    "list-mark.json": f"{CATALOG}/list-mark.json",
    "unicode.json": f"{RUN}/unicode.json",
}
PINS = {
    f"{CATALOG}/refs.f32": "7b620c1a2d81168ffd79371ab8ae493d8627e3c37fc813995781d53e00958c37",
    f"{CATALOG}/refs.json": "3fad702a46482d53b98cbe07accb784abc3fe767b004e2d943a274b88cbb3c2a",
    f"{CATALOG}/paper-catalog.json": "34d2b2cfbae7b7cdfbd597c5d6838275ef76fcf09321476a62636f2b6fe3bade",
    f"{CATALOG}/card-details.json": "5c819fdbdb817c8f950c07835eec9849fea98ee0608b6fb08a05a8bdc20b1263",
    f"{CATALOG}/list-mark.json": "1b9ac56f2ae6344e30bfca23159ac1d3cb1e928d3e87277b184e229c0ea4811f",
    f"{RUN}/unicode.json": "6b9a76306caa69248a8abca62349d48cc71067f9d94f26a689335a356c7e7cb3",
    f"{MODEL}/Manifest.json": "36815b95e47ae8bcdedb70b5ea54d6e4842287e6aae34df5d4f2d11f13aabdbc",
    f"{MODEL}/Data/com.apple.CoreML/model.mlmodel": "ddde4ea092b8be26f105b16487d9bbc7ab363b3f8198d555c95b5dc38514b356",
    f"{MODEL}/Data/com.apple.CoreML/weights/weight.bin": "5225cffb90f81f5396568ccefec2b64529e7d87629ee0e0e317ad4916d44d91e",
    f"{UPSTREAM}/src/turbojpeg.h": "ee8e591463a70bdd35ec66edf5fee562adfa9c95a3d537571fb954086940226d",
    f"{UPSTREAM}/LICENSE.md": "ba6bceebcba0fdd35488477c2cca8c4632ce82c74dbfbc87d886ce6fc4433579",
    f"{UPSTREAM}/README.ijg": "75815e3bf6484201a3c3d17a1bbf10f2e8e3237f84df10a2357ea896db2a81d6",
    f"{CODEC}/build-iphoneos-v2/libturbojpeg.a": "15f18e4dbbbe255c1d7561407a0ad3efc88d79281586307e9d7b57b5fce2e9c7",
    f"{CODEC}/build-iphonesimulator-v2/libturbojpeg.a": "2bc814f43aa6de94e2bace3e7981911b2aab349fa15f448be7500234a6e0e3a2",
}
DIMENSIONS = 512
ODD_LAYOUTS = {
    "planar", "vanguard", "scheme", "emblem", "art_series", "front_card", "double_faced_token",
}


# Old-frame foils whose published picture shows no shooting star.
STARLESS_FOILS = {
    "0032a2ab-a385-47e4-843b-1ac677032dc4",  # Elvish Aberration, Arena League 2003
    "28a3f78c-f7c1-4257-95cc-09d10022abba",  # Silent Specter, Onslaught prerelease
    "5111a9a3-a92d-4677-8974-20800256dd4f",  # Feral Throwback, Legions prerelease
    "90344750-1db7-4f9b-91ab-00117033ce38",  # Volcanic Hammer, Junior Super Series
    "a3ac85d2-186b-46f9-853e-6ee23210540a",  # Soul Collector, Scourge prerelease
}


DETAILS = (
    "set_code", "set_name", "rarity", "type_line", "oracle_text", "mana_cost", "power", "toughness",
    "loyalty", "defense", "color_identity", "card_kingdom_url", "card_kingdom_foil_url",
)


# Foil processes other than ordinary foil; see FoilTreatment in the app. When a card has two, the first one counts.
TREATMENTS = (
    "oilslick", "surgefoil", "galaxyfoil", "silverfoil", "ripplefoil", "rainbowfoil", "doublerainbow", "halofoil",
    "firstplacefoil", "embossed", "textured", "fracturefoil", "stepandcompleat", "raisedfoil", "manafoil", "gilded",
    "confettifoil", "neonink", "chocobotrackfoil", "invisibleink", "facetfoil", "dazzlefoil", "glossy",
    "dragonscalefoil", "cosmicfoil", "singularityfoil",
)


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def put_json(path: Path, data: dict | list) -> None:
    path.write_text(json.dumps(data, sort_keys=True, separators=(",", ":")) + "\n")


def verify_inputs(research: Path) -> None:
    for name, checksum in PINS.items():
        path = research / name
        if path.is_symlink() or not path.is_file() or digest(path) != checksum:
            raise ValueError(f"Missing or changed pinned input: {name}")


def catalog_row(card: dict) -> dict:
    """The fields the app compares with a scan; see OfflineCatalogRow."""
    row = {
        "id": card["id"],
        "name": card["name"],
        "set": card["set"],
        "collector_number": card["collector_number"],
        "artist": card["artist"] or "",
        "year": int(card["released_at"][:4]),
        "promo": bool(card["promo"]) or card["set_type"] == "promo",
        "odd": card["layout"] in ODD_LAYOUTS or bool(card["oversized"])
        or card["set_type"] == "memorabilia" or card["set"] == "unk",
    }
    # Only a printing sold in a single finish settles it; etched cards count as foil.
    if len({finish == "nonfoil" for finish in card["finishes"]}) == 1:
        row["foil"] = "nonfoil" not in card["finishes"]
    if has_foil_star(card):
        row["foil_star"] = True
    elif has_old_frame_foil(card) and card["id"] not in STARLESS_FOILS:
        row["may_have_foil_star"] = True
    return row


def has_old_frame_foil(card: dict) -> bool:
    return "foil" in card["finishes"] and card["frame"] == "1997"


def has_foil_star(card: dict) -> bool:
    """Whether this printing's foil copies carry the shooting star; see OfflineFoilStar.

    Old-frame foils from other years, such as Time Spiral Timeshifted, may have it too, but that wasn't checked.
    """
    return (
        has_old_frame_foil(card) and "1999" <= card["released_at"][:4] <= "2003"
        and card["id"] not in STARLESS_FOILS
    )


def foil_treatment(card: dict) -> str | None:
    """How this printing's foil copies are made, or None for ordinary foil and for no foil.

    A printing sold both in foil and etched has none, because only the person knows which copy it is; see write_treatments.
    """
    tags = card.get("promo_types") or []
    unknown = [tag for tag in tags if tag.endswith("foil") and tag not in TREATMENTS]
    if unknown:
        raise ValueError(f"Add the new foil treatment {unknown[0]} here and to FoilTreatment in the app")
    if "foil" not in card["finishes"]:
        return "etched" if "etched" in card["finishes"] else None
    if "etched" in card["finishes"]:
        return None
    # The card data doesn't tag these.
    if card["set_type"] == "from_the_vault":
        return "fromthevault"
    return next((treatment for treatment in TREATMENTS if treatment in tags), None)


def write_treatments(research: Path, bundle: Path) -> None:
    """The printings of each foil treatment, and those sold both in foil and etched; see FoilTreatments."""
    printings: dict[str, list[str]] = {}
    for card in json.loads((research / CATALOG / "paper-catalog.json").read_text()):
        treatment = foil_treatment(card)
        if {"foil", "etched"} <= set(card["finishes"]):
            printings.setdefault("foil_or_etched", []).append(card["id"])
        elif treatment:
            printings.setdefault(treatment, []).append(card["id"])
    put_json(bundle / "treatments.json", printings)


def write_catalog(research: Path, bundle: Path) -> None:
    """One catalog row per printing, and the row that owns each reference vector."""
    cards = {card["id"]: card for card in json.loads((research / CATALOG / "paper-catalog.json").read_text())}
    owners = [reference[0] for reference in json.loads((research / CATALOG / "refs.json").read_text())]
    positions = {card_id: index for index, card_id in enumerate(dict.fromkeys(owners))}
    put_json(bundle / "catalog.json", [catalog_row(cards[card_id]) for card_id in positions])
    put_json(bundle / "index.json", {
        "dimensions": DIMENSIONS, "vector_owners": [positions[owner] for owner in owners],
    })


def write_details(research: Path, bundle: Path) -> None:
    """The card details that the API would add to a recognized card; see OfflineCardDetails."""
    cards = json.loads((research / CATALOG / "card-details.json").read_text())
    database = sqlite3.connect(bundle / "details.sqlite")
    columns = ", ".join(f"{name} TEXT" for name in DETAILS)
    database.execute(f"CREATE TABLE details (id TEXT PRIMARY KEY, {columns}) WITHOUT ROWID")
    database.executemany(
        f"INSERT INTO details VALUES ({', '.join('?' * (len(DETAILS) + 1))})",
        ([card["scryfall_id"], *(card.get(name) for name in DETAILS)] for card in cards),
    )
    database.commit()
    database.close()


def copy_model(research: Path, scratch: Path, bundle: Path) -> None:
    for name in PINS:
        if name.startswith(MODEL + "/"):
            relative = Path(name).relative_to(MODEL)
            target = scratch / "clip-image-fp32.mlpackage" / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(research / name, target)
    subprocess.run([
        "xcrun", "coremlcompiler", "compile",
        str(scratch / "clip-image-fp32.mlpackage"), str(bundle),
    ], check=True)
    if not (bundle / "clip-image-fp32.mlmodelc").is_dir():
        raise ValueError("Core ML compiler did not produce the expected model")


def create_bundle(research: Path, scratch: Path) -> Path:
    bundle = scratch / "OfflineRecognition"
    bundle.mkdir()
    for name, source in COPIED.items():
        shutil.copyfile(research / source, bundle / name)
    write_catalog(research, bundle)
    write_details(research, bundle)
    write_treatments(research, bundle)
    for notice in ("LICENSE.md", "README.ijg"):
        shutil.copyfile(research / UPSTREAM / notice, bundle / f"libjpeg-turbo-{notice}")
    copy_model(research, scratch, bundle)
    manifest = {}
    for path in bundle.rglob("*"):
        if path.is_symlink() or not (path.is_file() or path.is_dir()):
            raise ValueError(f"Unsupported bundle item: {path}")
        if path.is_file():
            manifest[path.relative_to(bundle).as_posix()] = digest(path)
    put_json(bundle / "manifest.json", manifest)
    return bundle


def create_xcframework(research: Path, scratch: Path) -> Path:
    headers = scratch / "Headers"
    headers.mkdir()
    shutil.copyfile(research / UPSTREAM / "src/turbojpeg.h", headers / "turbojpeg.h")
    (headers / "module.modulemap").write_text(
        'module TurboJPEG { header "turbojpeg.h" export * }\n'
    )
    output = scratch / "TurboJPEG.xcframework"
    command = ["xcodebuild", "-create-xcframework"]
    for sdk in ("iphoneos", "iphonesimulator"):
        archive = research / CODEC / f"build-{sdk}-v2" / "libturbojpeg.a"
        command += ["-library", str(archive), "-headers", str(headers)]
    subprocess.run(command + ["-output", str(output)], check=True)
    variants = plistlib.loads((output / "Info.plist").read_bytes())["AvailableLibraries"]
    actual = {
        (entry["SupportedPlatform"], entry.get("SupportedPlatformVariant"),
         tuple(entry["SupportedArchitectures"]))
        for entry in variants
    }
    if actual != {("ios", None, ("arm64",)), ("ios", "simulator", ("arm64",))}:
        raise ValueError(f"Unexpected XCFramework variants: {actual}")
    for notice in ("LICENSE.md", "README.ijg"):
        shutil.copyfile(research / UPSTREAM / notice, output / notice)
    return output


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("research_root", type=Path, help="Local mtg-recognition-spike root")
    research = parser.parse_args().research_root.resolve(strict=True)
    output = ROOT / "tmp/offline-recognition"
    library = ROOT / "apps/ios/MTGScannerKit/.offline-assets"
    bundle_target = output / "OfflineRecognition"
    library_target = library / "TurboJPEG.xcframework"
    if bundle_target.exists() or bundle_target.is_symlink():
        parser.error(f"Refusing to overwrite existing stage: {bundle_target}")
    for target in (bundle_target, library_target):
        if target.resolve() != target:
            parser.error(f"Refusing symlinked output path: {target}")
    verify_inputs(research)
    output.mkdir(parents=True, exist_ok=True)
    library.mkdir(parents=True, exist_ok=True)
    if not library_target.exists():
        with tempfile.TemporaryDirectory(prefix=".staging-", dir=library) as scratch:
            create_xcframework(research, Path(scratch)).rename(library_target)
    with tempfile.TemporaryDirectory(prefix=".staging-", dir=output) as scratch:
        create_bundle(research, Path(scratch)).rename(bundle_target)
    print(f"Staged {bundle_target}\nUsing {library_target}")


if __name__ == "__main__":
    main()
