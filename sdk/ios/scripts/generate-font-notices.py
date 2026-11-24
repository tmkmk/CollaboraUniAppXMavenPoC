#!/usr/bin/env python3
"""Collect font license evidence by matching packaged bytes to unpacked source files."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def license_name(name: str) -> bool:
    upper = name.upper()
    return upper.startswith(("OFL", "LICENSE", "LICENCE", "COPYING", "COPYRIGHT", "NOTICE"))


def generate(engine: Path, manifest_path: Path, output: Path) -> None:
    unpacked = engine / "workdir/UnpackedTarball"
    fonts = engine / "instdir/share/fonts/truetype"
    if not unpacked.is_dir() or not fonts.is_dir() or output.exists():
        raise ValueError("source build directories missing or output already exists")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    files = [item for pack in manifest["packs"] for item in pack["files"]]
    targets = {}
    for item in files:
        path = fonts / item["path"]
        if not path.is_file() or path.is_symlink() or sha256(path) != item["sha256"]:
            raise ValueError("packaged font source differs from signed manifest: " + item["path"])
        targets.setdefault(path.name, []).append(item)
    found = {item["path"]: [] for item in files}
    for folder, dirs, names in os.walk(unpacked, followlinks=False):
        dirs[:] = [name for name in dirs if not (Path(folder) / name).is_symlink()]
        for name in set(names).intersection(targets):
            path = Path(folder) / name
            if not path.is_file() or path.is_symlink():
                continue
            digest = sha256(path)
            for item in targets[name]:
                if digest == item["sha256"]:
                    found[item["path"]].append(path)
    # Some build inputs are standalone font files in external/tarballs.
    tarballs = engine / "external/tarballs"
    if tarballs.is_dir():
        for path in tarballs.iterdir():
            if not path.is_file() or path.is_symlink(): continue
            for name, entries in targets.items():
                if path.name == name or path.name.endswith("-" + name):
                    digest = sha256(path)
                    for item in entries:
                        if item["sha256"] == digest: found[item["path"]].append(path)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="collabora-notices-", dir=output.parent) as temp:
        stage = Path(temp) / output.name
        stage.mkdir()
        records = []
        for item in files:
            sources = []
            for path in found[item["path"]]:
                package = unpacked / path.relative_to(unpacked).parts[0] if unpacked in path.parents else None
                candidates = []
                directory = path.parent
                while package is not None and (directory == package or package in directory.parents):
                    for license_file in directory.iterdir():
                        if license_file.is_file() and not license_file.is_symlink() and license_name(license_file.name):
                            rel = license_file.relative_to(unpacked)
                            target = stage / "licenses" / rel
                            target.parent.mkdir(parents=True, exist_ok=True)
                            if not target.exists(): shutil.copyfile(license_file, target)
                            candidates.append((Path("licenses") / rel).as_posix())
                    if directory == package: break
                    directory = directory.parent
                sources.append({"source": path.relative_to(engine).as_posix(), "licenseEvidence": sorted(candidates)})
            records.append({"font": item["path"], "sha256": item["sha256"], "sources": sources})
        unresolved = [r for r in records if not r["sources"] or not any(s["licenseEvidence"] for s in r["sources"])]
        (stage / "font-license-evidence.json").write_text(json.dumps({"fonts": records}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        lines = ["# 字体许可证据", "", "本目录通过字体文件名和 SHA-256 与本次上游解压源文件逐一匹配，复制同目录及上级目录中的许可证、版权和 NOTICE 文件；记录是来源证据，仍需逐项审核适用条款。", "", f"字体总数：{len(records)}；未找到源或许可证证据：{len(unresolved)}。", "", "完整路径、哈希及证据见 font-license-evidence.json。", "", "## 待核对", ""]
        lines.extend(["- " + row["font"] for row in unresolved] or ["无。"])
        (stage / "NOTICE.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
        os.rename(stage, output)
    print(f"fonts={len(records)} unresolved={len(unresolved)} output={output}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine-root", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        generate(args.engine_root.resolve(), args.manifest.resolve(), args.output.absolute())
    except (OSError, ValueError, KeyError, json.JSONDecodeError) as error:
        print(f"font notice generation failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
