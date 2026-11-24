#!/usr/bin/env python3
"""Populate isolated HBuilderX template projects for iOS UTS acceptance.

Run on the Mac after `cli project create`; source projects are never edited.
`--framework` is required for a real UTS compile. Without it this command only
prepares the host and never claims that the plug-in can compile.
"""

import argparse
import re
import shutil
from pathlib import Path
from typing import Optional


HERE = Path(__file__).resolve().parent
PLUGIN = HERE.parent / "uni_modules" / "mac-collabora-editor"
APPID = "__UNI__F0C9ECB"


def prepare(project: Path, kind: str, framework: Optional[Path]) -> None:
    if not (project / "manifest.json").is_file() or not (project / "pages.json").is_file():
        raise ValueError(f"Not a HBuilderX project: {project}")
    if kind not in ("uniapp", "uniappx"):
        raise ValueError(kind)
    target = project / "uni_modules" / "mac-collabora-editor"
    if target.exists():
        shutil.rmtree(target)
    shutil.copytree(PLUGIN, target, ignore=shutil.ignore_patterns("Frameworks", "__pycache__"))
    if framework:
        if not framework.is_dir() or framework.suffix != ".xcframework":
            raise ValueError("--framework must name a built .xcframework")
        dest = target / "utssdk" / "app-ios" / "Frameworks" / framework.name
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(framework, dest)

    diagnostics = project / "uni_modules" / "collabora-acceptance-only" / "utssdk" / "app-ios"
    diagnostics.mkdir(parents=True, exist_ok=True)
    shutil.copy2(HERE / "templates" / "diagnostics.uts", diagnostics / "index.uts")
    shutil.copy2(HERE / "templates" / "AcceptanceDiagnostics.swift", diagnostics / "AcceptanceDiagnostics.swift")
    shutil.copy2(HERE / "templates" / "diagnostics-package.json", diagnostics.parent.parent / "package.json")
    page = project / "pages" / "index" / ("index.vue" if kind == "uniapp" else "index.uvue")
    shutil.copy2(HERE / "templates" / ("index.vue" if kind == "uniapp" else "index.uvue"), page)
    manifest = project / "manifest.json"
    content = manifest.read_text(encoding="utf-8")
    content, count = re.subn(r'("appid"\s*:\s*")[^"]+("\s*,)', r'\g<1>' + APPID + r'\2', content, count=1)
    if count != 1:
        raise ValueError("Cannot locate manifest appid")
    manifest.write_text(content, encoding="utf-8")
    print(f"prepared {kind}: {project} ({'framework present' if framework else 'framework pending'})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--uniapp", type=Path, required=True)
    parser.add_argument("--uniappx", type=Path, required=True)
    parser.add_argument("--framework", type=Path)
    args = parser.parse_args()
    prepare(args.uniapp.resolve(), "uniapp", args.framework.resolve() if args.framework else None)
    prepare(args.uniappx.resolve(), "uniappx", args.framework.resolve() if args.framework else None)
