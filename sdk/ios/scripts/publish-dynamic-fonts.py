#!/usr/bin/env python3
"""Publish an Ed25519-signed, data-only iOS font pack to a new local directory."""
from __future__ import annotations
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unicodedata
import zipfile

ID = re.compile(r"^[A-Za-z0-9_.-]{1,128}$")
ALLOWED_EXTENSIONS = {".ttf", ".otf", ".ttc"}
FONT_MAGIC = {b"\x00\x01\x00\x00", b"OTTO", b"ttcf", b"true"}


def digest_file(path: Path) -> tuple[int, str]:
    sha = hashlib.sha256()
    count = 0
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            count += len(block)
            sha.update(block)
    return count, sha.hexdigest()


def publish(fonts: Path, output: Path, key_path: Path, engine: str, web: str, version: str, repository: Path, openssl: str = "openssl") -> None:
    if not all(ID.fullmatch(value) and value not in {".", ".."} for value in (engine, web, version)):
        raise ValueError("engine, web and version identifiers must use letters, digits, dot, dash or underscore")
    if not fonts.is_dir() or output.exists():
        raise ValueError("font source missing or output already exists")
    if not key_path.is_file():
        raise ValueError("private signing key does not exist")
    repository = repository.resolve()
    if not repository.is_dir():
        raise ValueError("repository root does not exist")
    if any(key_path == parent or parent in key_path.parents for parent in (repository, fonts, output)):
        raise ValueError("private signing key must be outside the repository and publication inputs")
    public_result = subprocess.run([openssl, "pkey", "-in", str(key_path), "-pubout", "-outform", "DER"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, check=False)
    if public_result.returncode != 0 or len(public_result.stdout) != 44 or not public_result.stdout.startswith(bytes.fromhex("302a300506032b6570032100")):
        raise ValueError("signing key must be an unencrypted Ed25519 PEM private key")
    entries = []
    seen = set()
    for path in sorted(fonts.rglob("*")):
        if path.is_symlink():
            raise ValueError("font source contains a symbolic link")
        if path.is_dir():
            continue
        # CoreText on macOS rejects this upstream color font; retain it in the
        # bundled fallback until its behavior on the target iOS device is verified.
        if path.relative_to(fonts).as_posix() == "NotoColorEmoji.ttf":
            continue
        if not path.is_file() or path.suffix.lower() not in ALLOWED_EXTENSIONS:
            raise ValueError(f"unsupported font source file: {path.name}")
        relative = path.relative_to(fonts).as_posix()
        if len(relative.encode("utf-8")) > 512 or unicodedata.normalize("NFD", relative).casefold() in seen or any(part in ("", ".", "..") for part in relative.split("/")) or any(unicodedata.category(c) == "Cc" for c in relative) or "\\" in relative:
            raise ValueError("invalid or duplicate font path")
        seen.add(unicodedata.normalize("NFD", relative).casefold())
        with path.open("rb") as stream:
            if stream.read(4) not in FONT_MAGIC:
                raise ValueError(f"invalid font header: {path.name}")
        size, sha = digest_file(path)
        entries.append((path, {"path": relative, "size": size, "sha256": sha}))
    expanded = sum(entry["size"] for _, entry in entries)
    if not entries or len(entries) > 20000 or not 0 < expanded <= 2 * 1024 * 1024 * 1024:
        raise ValueError("font pack is empty or exceeds the installer limits")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="collabora-publish-", dir=output.parent) as temp:
        stage = Path(temp) / output.name
        stage.mkdir()
        archive = stage / "font-pack.zip"
        with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, allowZip64=True) as zip_file:
            for path, entry in entries:
                zip_file.write(path, entry["path"])
        compressed, sha = digest_file(archive)
        if not 0 < compressed <= 512 * 1024 * 1024:
            raise ValueError("compressed pack exceeds the installer limits")
        filename = f"fonts-{sha}.zip"
        archive.rename(stage / filename)
        manifest = {"schemaVersion": 1, "platform": "ios", "bridgeProtocol": 1,
                    "engineBuildId": engine, "resourceVersion": version, "webBuildId": web,
                    "packs": [{"id": "fonts", "required": True, "kind": "data", "url": filename,
                               "compressedBytes": compressed, "expandedBytes": expanded, "sha256": sha,
                               "mount": "fonts/truetype", "files": [entry for _, entry in entries]}]}
        encoded = json.dumps(manifest, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        if len(encoded) > 8 * 1024 * 1024:
            raise ValueError("manifest exceeds the installer limit")
        (stage / "manifest.json").write_bytes(encoded)
        signature_path = stage / "manifest.sig"
        signed = subprocess.run([openssl, "pkeyutl", "-sign", "-rawin", "-inkey", str(key_path), "-in", str(stage / "manifest.json"), "-out", str(signature_path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, check=False)
        if signed.returncode != 0 or not signature_path.is_file() or signature_path.stat().st_size != 64:
            raise ValueError("OpenSSL failed to sign the manifest with Ed25519")
        os.rename(stage, output)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fonts", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--private-key", required=True, type=Path, help="external Ed25519 PEM private key, never included in the output")
    parser.add_argument("--repository-root", required=True, type=Path, help="repository root; private key must be outside it")
    parser.add_argument("--openssl", default="openssl", help="OpenSSL 1.1.1 or newer executable")
    parser.add_argument("--engine-build-id", required=True)
    parser.add_argument("--web-build-id", required=True)
    parser.add_argument("--resource-version", required=True)
    args = parser.parse_args()
    try:
        publish(args.fonts.resolve(), args.output.absolute(), args.private_key.resolve(), args.engine_build_id, args.web_build_id, args.resource_version, args.repository_root, args.openssl)
    except (OSError, ValueError, ImportError) as error:
        print(f"resource publication failed: {error}", file=sys.stderr)
        return 1
    print(f"signed font pack prepared: {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
