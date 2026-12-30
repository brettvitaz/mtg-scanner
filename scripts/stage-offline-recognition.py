#!/usr/bin/env python3
"""Stage pinned local debug inputs; never copy scan fixtures or download files."""
import argparse
import hashlib
import json
import plistlib
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUN = "integrated-native-clean20-20261119"
CODEC = "jpeg-shared-20261117"
UPSTREAM = f"{CODEC}/libjpeg-turbo-3.2.1"
MODEL = "coreml-conversion-20261116/clip-image-fp32.mlpackage"
ASSETS = {
    "base.f32": "ba3f7646e889f686f7731a9e331ac8975c2bba0487508f00e2f12542bbca71fb",
    "faces.f32": "69f2c3426caac7989f903667f6d300b9746fb4dc8789be79f4a5de707a9c9fd7",
    "catalog.json": "6e4b77bab72922e7291425713606269709dd90e982b4704bd3e8c2eb862ec1a5",
    "metadata.json": "c8a9257574ada4d4235b0a2589f5b9209969661bdeda67a83903b621a2fc587b",
    "unicode.json": "6b9a76306caa69248a8abca62349d48cc71067f9d94f26a689335a356c7e7cb3",
}
EXTRA = {
    f"{RUN}/config.json": "901e36467563cb2244ae7c69a2f583e38284218cccfe7f306022bbb8ccd26827",
    f"{MODEL}/Manifest.json": "36815b95e47ae8bcdedb70b5ea54d6e4842287e6aae34df5d4f2d11f13aabdbc",
    f"{MODEL}/Data/com.apple.CoreML/model.mlmodel": "ddde4ea092b8be26f105b16487d9bbc7ab363b3f8198d555c95b5dc38514b356",
    f"{MODEL}/Data/com.apple.CoreML/weights/weight.bin": "5225cffb90f81f5396568ccefec2b64529e7d87629ee0e0e317ad4916d44d91e",
    f"{UPSTREAM}/src/turbojpeg.h": "ee8e591463a70bdd35ec66edf5fee562adfa9c95a3d537571fb954086940226d",
    f"{UPSTREAM}/LICENSE.md": "ba6bceebcba0fdd35488477c2cca8c4632ce82c74dbfbc87d886ce6fc4433579",
    f"{UPSTREAM}/README.ijg": "75815e3bf6484201a3c3d17a1bbf10f2e8e3237f84df10a2357ea896db2a81d6",
    f"{CODEC}/build-iphoneos-v2/libturbojpeg.a": "15f18e4dbbbe255c1d7561407a0ad3efc88d79281586307e9d7b57b5fce2e9c7",
    f"{CODEC}/build-iphonesimulator-v2/libturbojpeg.a": "2bc814f43aa6de94e2bace3e7981911b2aab349fa15f448be7500234a6e0e3a2",
}
CONFIG_FIELDS = ("n", "d", "f", "parent_ids", "face_parent_indices", "ids", "top_k")


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def put_json(path: Path, data: dict) -> None:
    path.write_text(json.dumps(data, sort_keys=True, separators=(",", ":")) + "\n")


def asset_source(name: str) -> str:
    directory = "swift-retrieval-parity-20261118" if name.endswith(".f32") else RUN
    return f"{directory}/{name}"


def verify_inputs(research: Path) -> None:
    pins = EXTRA | {asset_source(name): checksum for name, checksum in ASSETS.items()}
    for name, checksum in pins.items():
        path = research / name
        if path.is_symlink() or not path.is_file() or digest(path) != checksum:
            raise ValueError(f"Missing or changed pinned input: {name}")


def copy_model(research: Path, scratch: Path, bundle: Path) -> None:
    for name in EXTRA:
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
    for name in ASSETS:
        shutil.copyfile(research / asset_source(name), bundle / name)
    config = json.loads((research / RUN / "config.json").read_text())
    put_json(bundle / "config.json", {field: config[field] for field in CONFIG_FIELDS})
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
    for target in (output / "OfflineRecognition", library / "TurboJPEG.xcframework"):
        if target.exists() or target.is_symlink():
            parser.error(f"Refusing to overwrite existing stage: {target}")
        if target.resolve() != target:
            parser.error(f"Refusing symlinked output path: {target}")
    verify_inputs(research)
    output.mkdir(parents=True, exist_ok=True)
    library.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".staging-", dir=output) as bundle_tmp:
        with tempfile.TemporaryDirectory(prefix=".staging-", dir=library) as library_tmp:
            bundle = create_bundle(research, Path(bundle_tmp))
            xcframework = create_xcframework(research, Path(library_tmp))
            bundle.rename(output / bundle.name)
            xcframework.rename(library / xcframework.name)
    print(f"Staged {output / bundle.name}\nStaged {library / xcframework.name}")


if __name__ == "__main__":
    main()
