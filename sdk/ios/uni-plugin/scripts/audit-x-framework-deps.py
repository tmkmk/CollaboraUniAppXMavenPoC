#!/usr/bin/env python3
"""List unresolved @rpath framework dependencies in an iOS app bundle."""

import argparse
import json
import plistlib
import re
import subprocess
from pathlib import Path


RPATH_FRAMEWORK = re.compile(r"@rpath/([^/]+)\.framework/([^\s]+)")


def dependencies(binary: Path) -> set[str]:
    output = subprocess.check_output(["otool", "-L", str(binary)], text=True)
    return {match.group(1) for match in RPATH_FRAMEWORK.finditer(output)}


def bundle_executable(bundle: Path) -> Path:
    with (bundle / "Info.plist").open("rb") as stream:
        name = plistlib.load(stream)["CFBundleExecutable"]
    binary = bundle / name
    if not binary.is_file():
        raise FileNotFoundError(binary)
    return binary


def audit(app: Path, sdk_libs: Path) -> list[dict[str, str]]:
    frameworks = app / "Frameworks"
    binaries = [bundle_executable(app)]
    binaries.extend(
        bundle_executable(framework) for framework in frameworks.glob("*.framework")
    )
    missing = []
    for binary in binaries:
        for name in sorted(dependencies(binary)):
            if (frameworks / f"{name}.framework" / name).is_file():
                continue
            source = sdk_libs / f"{name}.xcframework" / "ios-arm64" / f"{name}.framework"
            missing.append({"referencedBy": str(binary), "name": name,
                            "sdkSource": str(source) if source.is_dir() else ""})
    return missing


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--sdk-libs", required=True, type=Path)
    args = parser.parse_args()
    missing = audit(args.app, args.sdk_libs)
    print(json.dumps(missing, indent=2))
    if missing:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
