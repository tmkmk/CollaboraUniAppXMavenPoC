"""Extract the fixed upstream archive safely into a new Mac-only checkout."""
import hashlib
from pathlib import Path
import sys
import tarfile

root = Path.home() / 'collabora-build'
archive = root / 'downloads/upstream-6c172ae.tar.gz'
expected = sys.argv[1]
with archive.open('rb') as stream:
    digest = hashlib.file_digest(stream, 'sha256').hexdigest()
if digest != expected:
    raise SystemExit('Archive SHA256 mismatch; source not extracted.')
destination = root / 'src/online-6c172ae'
if destination.exists():
    raise SystemExit('Source destination exists; preserve it and inspect progress.')
destination.mkdir(parents=True)
with tarfile.open(archive) as source:
    source.extractall(destination, filter='data')
(destination / 'SOURCE_BASELINE.txt').write_text(
    'upstreamCommit=6c172ae2c9ba34bdde6a773e81449e16a2e28a6e\n'
    'archiveSHA256=' + digest + '\n'
    'Local Android/Web modifications not applied; binary equivalence to Android 0.1.14 is unverified.\n')
print('Extracted fixed upstream source:', destination)
