#!/usr/bin/env python3
"""Fail classic acceptance packaging if HBuilder JS and UTS Swift drift apart."""

import argparse
import hashlib
import json
from pathlib import Path


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--export", type=Path, required=True, help="HBuilder unpackage/resources")
    parser.add_argument("--host", type=Path, required=True, help="isolated classic host root")
    args = parser.parse_args()
    exported = args.export.resolve(strict=True)
    host = args.host.resolve(strict=True)
    marker = host / ".collabora-acceptance.json"
    if not marker.is_file() or not isinstance(json.loads(marker.read_text(encoding="utf-8")), dict):
        raise SystemExit("Expected the isolated classic acceptance host")

    pairs = (
        (exported / "__UNI__F0C9ECB", host / "HBuilder-Hello/HBuilder-Hello/Pandora/apps/__UNI__F0C9ECB"),
        (exported / "uni_modules/mac-collabora-editor/utssdk/app-ios/src",
         host / "HBuilder-Hello/UTSPlugins/mac-collabora-editor/app-ios/src"),
    )
    checked = 0
    for source_root, target_root in pairs:
        if not source_root.is_dir() or not target_root.is_dir():
            raise SystemExit(f"Missing export or host directory: {source_root} / {target_root}")
        for source in source_root.rglob("*"):
            if not source.is_file():
                continue
            relative = source.relative_to(source_root)
            target = target_root / relative
            if not target.is_file():
                raise SystemExit(f"Stale or missing classic host resource: {target}")
            if relative.as_posix() == "www/manifest.json":
                # The acceptance package allocator sets its own app version.
                source_manifest = json.loads(source.read_text(encoding="utf-8"))
                target_manifest = json.loads(target.read_text(encoding="utf-8"))
                source_manifest.pop("version", None)
                target_manifest.pop("version", None)
                matches = source_manifest == target_manifest
            else:
                matches = digest(source) == digest(target)
            if not matches:
                raise SystemExit(f"Stale or missing classic host resource: {target}")
            checked += 1
    app_service = pairs[0][1] / "www/app-service.js"
    swift = pairs[1][1] / "index.swift"
    if not app_service.is_file() or not swift.is_file():
        raise SystemExit("Expected generated app-service.js and UTS index.swift")
    if b"UnoArguments" in app_service.read_bytes() or b"UnoArguments" in swift.read_bytes():
        raise SystemExit("Old UNO bridge type remains in classic host")
    print(f"Classic HBuilder app resources and UTS Swift match: {checked} files")
    print(f"app-service.js sha256 {digest(app_service)}")
    print(f"index.swift sha256 {digest(swift)}")


if __name__ == "__main__":
    main()
