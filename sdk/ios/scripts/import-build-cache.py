"""Reuse only archives matching the fixed checkout's download.lst SHA-256."""
import hashlib
import json
from pathlib import Path
import re
import shutil

root = Path.home() / 'collabora-build'
source = root / 'src/online-6c172ae/engine'
cache = root / 'downloads/android-tarballs'
target = source / 'external/tarballs'
variables = dict(re.findall(r'^(?:export\s+)?([A-Z0-9_]+)\s*:=\s*(.*?)\s*$',
                            (source / 'download.lst').read_text(), re.MULTILINE))

def expand(value):
    for _ in range(10):
        result = re.sub(r'\$\(([A-Z0-9_]+)\)', lambda match: variables.get(match[1], match[0]), value)
        if result == value:
            return result
        value = result
    raise ValueError('Recursive archive variable')

report = dict(imported=[], missing=[], rejected=[])
target.mkdir(parents=True, exist_ok=True)
for key, value in variables.items():
    suffix = next((item for item in ('_TARBALL', '_TTF', '_JAR') if key.endswith(item)), None)
    if suffix is None:
        continue
    name = expand(value)
    digest = variables.get(key.removesuffix(suffix) + '_SHA256SUM', '')
    if Path(name).name != name or not re.fullmatch('[a-f0-9]{64}', digest):
        report['rejected'].append(name)
        continue
    archive = cache / name
    if not archive.is_file():
        report['missing'].append(name)
        continue
    with archive.open('rb') as stream:
        actual = hashlib.file_digest(stream, 'sha256').hexdigest()
    if actual != digest:
        report['rejected'].append(name)
        continue
    destination = target / name
    if destination.exists():
        with destination.open('rb') as stream:
            if hashlib.file_digest(stream, 'sha256').hexdigest() != digest:
                raise RuntimeError('Existing destination differs: ' + name)
    else:
        shutil.copyfile(archive, destination)
    report['imported'].append(name)
(root / 'logs/build-cache-import.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps({key: len(value) for key, value in report.items()}))
