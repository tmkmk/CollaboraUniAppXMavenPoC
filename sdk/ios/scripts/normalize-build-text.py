"""Normalize build text in the disposable Mac checkout; preserve originals."""
from pathlib import Path

root = Path.home() / 'collabora-build/src/online-6c172ae'
extensions = {'.sh', '.pl', '.pm', '.py', '.in', '.ac', '.am', '.mk', '.m4', '.conf',
              '.c', '.cc', '.cpp', '.cxx', '.h', '.hpp', '.hxx', '.s', '.S', '.patch',
              '.diff', '.0', '.1', '.2', '.3', '.java', '.js', '.ts', '.json', '.xml', '.xcu', '.xcs', '.txt', '.y', '.l',
              '.dat', '.dic', '.aff', '.idx', '.ulf', '.src', '.sdi', '.hrc', '.idl', '.ui'}
names = {'configure', 'config.sub', 'config.guess', 'Makefile', 'makefile', 'install-sh',
         'missing', 'depcomp', 'compile', 'autogen.input'}
changed = []
for path in root.rglob('*'):
    if any(part in {'workdir', 'workdir_for_build', 'instdir', '.git', 'tarballs'}
           for part in path.relative_to(root).parts):
        continue
    if path.is_symlink() or not path.is_file():
        continue
    if path.suffix not in extensions and path.name not in names:
        with path.open('rb') as stream:
            if stream.read(2) != b'#!':
                continue
    data = path.read_bytes()
    if b'\r\n' not in data or b'\0' in data:
        continue
    try:
        data.decode('utf-8')
    except UnicodeDecodeError:
        # Dictionary data also uses legacy single-byte encodings. Only line endings change.
        if 'dictionaries' not in path.relative_to(root).parts or path.suffix not in {'.dat', '.dic', '.aff', '.idx'}:
            continue
    path.write_bytes(data.replace(b'\r\n', b'\n'))
    changed.append(str(path.relative_to(root)))
record = root / 'NORMALIZED_LF_FILES.txt'
previous = record.read_text().splitlines() if record.exists() else []
record.write_text('\n'.join(sorted(set(previous + changed))) + '\n')
print('Normalized build text files:', len(changed))
