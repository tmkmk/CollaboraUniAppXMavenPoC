#!/usr/bin/env python3
"""Collect unmodified license evidence into a new delivery directory."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--online-source', type=Path, required=True)
    parser.add_argument('--zipfoundation-source', type=Path, required=True)
    parser.add_argument('--font-notices', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    online, ziproot, fonts = (p.resolve(strict=True) for p in (args.online_source, args.zipfoundation_source, args.font_notices))
    output = args.output.absolute()
    if output.exists() or output.is_symlink():
        raise SystemExit('output already exists')
    files = {
        'online/COPYING': online / 'COPYING',
        'online/browser/LICENSE': online / 'browser/LICENSE',
        'online/engine/COPYING': online / 'engine/COPYING',
        'online/engine/COPYING.LGPL': online / 'engine/COPYING.LGPL',
        'online/engine/COPYING.MPL': online / 'engine/COPYING.MPL',
        'ZIPFoundation/LICENSE': ziproot / 'LICENSE',
    }
    if not fonts.is_dir():
        raise SystemExit('font notices directory missing')
    for path in fonts.rglob('*'):
        if path.is_symlink() or not (path.is_dir() or path.is_file()):
            raise SystemExit('unsupported entry in font notices')
        if path.is_file():
            files['fonts/' + path.relative_to(fonts).as_posix()] = path
    for path in files.values():
        if path.is_symlink() or not path.is_file():
            raise SystemExit('required source missing or is a symlink: ' + str(path))
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='notices-', dir=output.parent) as tmp:
        staged = Path(tmp) / output.name
        staged.mkdir()
        records = []
        for name, source in sorted(files.items()):
            target = staged / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)
            data = target.read_bytes()
            records.append({'path': name, 'source': str(source), 'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()})
        info = '''# iOS third-party license evidence

The online source is the isolated fixed source snapshot identified as 6c172ae;
the embedded engine is its engine directory. ZIPFoundation is version 0.9.19,
upstream commit 02b6abe5f6eef7e3cbd5f247c5cc24e246efcfe0. Original files
are copied without modification; inventory.json records their source and SHA-256.
The fonts directory preserves the separately collected font notices, including
OpenSymbol source evidence. Its actual terms and redistribution conditions need
review; see fonts/NOTICE.md and the mapping files.

The source snapshot and build patches are maintained separately: fixed online
source at the recorded build source directory; iOS patches and build scripts in
sdk/ios/scripts/ of the project. Provide the applicable exact source and patches
with the release according to the licenses that apply. This directory is not a
complete dependency inventory: engine external packages, Web and build/runtime
dependencies and their licenses and source-delivery obligations remain to be
identified and reviewed. Collection is not a legal review or an assertion of
license compliance.
'''
        (staged / 'README.md').write_text(info, encoding='utf-8')
        (staged / 'inventory.json').write_text(json.dumps({'files': records}, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
        staged.rename(output)
    print('created', output, 'with', len(records), 'original files')


if __name__ == '__main__':
    main()
