#!/usr/bin/env python3
"""Prepare a relocatable, immutable iOS resource bundle from completed build outputs."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import sys
import tempfile

REQUIRED_ENGINE = (
    "rc", "fundamentalrc", "unorc", "program/bootstraprc", "program/versionrc",
    "udkapi.rdb", "offapi.rdb", "services.rdb", "services/services.rdb",
    "share/registry", "share/config/soffice.cfg", "share/fonts/truetype",
)
REQUIRED_WEB = ("cool.html", "bundle.js", "bundle.css", "global.js", "images")


def validate_source(root: Path, required: tuple[str, ...]) -> None:
    if not root.is_dir():
        raise ValueError(f"source directory missing: {root}")
    for name in required:
        path = root / name
        if not path.exists() or (path.is_file() and path.stat().st_size == 0):
            raise ValueError(f"required build output missing or empty: {path}")
        if path.is_dir() and not any(path.iterdir()):
            raise ValueError(f"required build directory empty: {path}")
    for path in root.rglob("*"):
        if path.is_symlink():
            raise ValueError(f"symbolic link is not accepted in build output: {path}")
        if not path.is_file() and not path.is_dir():
            raise ValueError(f"unsupported build output: {path}")


def copy_tree(source: Path, destination: Path, excluded: tuple[str, ...] = ()) -> None:
    for path in sorted(source.rglob("*")):
        relative = path.relative_to(source)
        if any(relative == Path(name) or Path(name) in relative.parents for name in excluded):
            if relative != Path("share/fonts/truetype/NotoColorEmoji.ttf"):
                continue
        target = destination / relative
        if path.is_dir():
            if target.exists() and not target.is_dir():
                raise ValueError(f"resource collision: {relative}")
            target.mkdir(parents=True, exist_ok=True)
        else:
            if target.exists():
                raise ValueError(f"resource collision: {relative}")
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, target)


def relocate_bootstrap(bundle: Path) -> None:
    rc = bundle / "rc"
    fundamental = bundle / "fundamentalrc"
    rc_text = rc.read_text(encoding="utf-8")
    fundamental_text = fundamental.read_text(encoding="utf-8")
    if "file://$APP_DATA_DIR/fundamentalrc" not in rc_text:
        raise ValueError("unexpected rc: cannot relocate URE_BOOTSTRAP")
    if "OSL_SOCKET_PATH=$APP_DATA_DIR/cache" not in fundamental_text:
        raise ValueError("unexpected fundamentalrc: cannot relocate socket path")
    rc_text = rc_text.replace("file://$APP_DATA_DIR", "$COLLABORA_RESOURCE_ROOT")
    fundamental_text = fundamental_text.replace("file:://$APP_DATA_DIR", "$COLLABORA_RESOURCE_ROOT")
    fundamental_text = fundamental_text.replace("file://$APP_DATA_DIR", "$COLLABORA_RESOURCE_ROOT")
    fundamental_text = fundamental_text.replace("OSL_SOCKET_PATH=$APP_DATA_DIR/cache", "OSL_SOCKET_PATH=$COLLABORA_CACHE_DIR")
    if "$APP_DATA_DIR" in rc_text or "$APP_DATA_DIR" in fundamental_text:
        raise ValueError("unhandled APP_DATA_DIR reference")
    rc.write_text(rc_text, encoding="utf-8")
    fundamental.write_text(fundamental_text, encoding="utf-8")


def build(engine: Path, web: Path, output: Path) -> None:
    validate_source(engine, REQUIRED_ENGINE)
    validate_source(web, REQUIRED_WEB)
    icu = list(engine.glob("icudt*l.dat"))
    if len(icu) != 1 or not icu[0].is_file() or icu[0].stat().st_size == 0:
        raise ValueError("expected exactly one nonempty icudt*l.dat in iOS resource output")
    if output.exists():
        raise ValueError(f"output already exists: {output}")
    if output.name != "CollaboraResources.bundle":
        raise ValueError("output name must be CollaboraResources.bundle")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="collabora-resources-", dir=output.parent) as temp:
        staged = Path(temp) / output.name
        staged.mkdir()
        # CoreText-compatible fonts are published in a signed data pack.
        # Keep the upstream color emoji font and dictionaries in the bundle.
        copy_tree(engine, staged, excluded=("share/fonts/truetype",))
        copy_tree(web, staged)
        relocate_bootstrap(staged)
        plist = {"CFBundleIdentifier": "io.github.tmkmk.collabora.resources", "CFBundleName": "CollaboraResources", "CFBundlePackageType": "BNDL", "CFBundleVersion": "1"}
        with (staged / "Info.plist").open("wb") as stream:
            plistlib.dump(plist, stream)
        inventory = []
        for path in sorted(staged.rglob("*")):
            if path.is_file():
                digest = hashlib.sha256()
                with path.open("rb") as stream:
                    for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                        digest.update(chunk)
                inventory.append({"path": path.relative_to(staged).as_posix(), "size": path.stat().st_size, "sha256": digest.hexdigest()})
        (staged / "resource-inventory.json").write_text(json.dumps({"files": inventory}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        os.rename(staged, output)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ios-resources", type=Path, required=True, help="engine/workdir/CustomTarget/ios/resources")
    parser.add_argument("--browser-dist", type=Path, required=True, help="built browser/dist (includes bundled JS/HTML)")
    parser.add_argument("--output", type=Path, required=True, help="new CollaboraResources.bundle path")
    args = parser.parse_args()
    try:
        build(args.ios_resources.resolve(), args.browser_dist.resolve(), args.output.absolute())
    except (OSError, ValueError) as error:
        print(f"resource bundle preparation failed: {error}", file=sys.stderr)
        return 1
    print(f"resource bundle prepared: {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
