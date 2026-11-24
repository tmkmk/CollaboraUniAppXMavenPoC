#!/bin/bash
# Export an existing device build; this does not build or claim device acceptance.
set -eu
configuration="${1:?Usage: package-framework.sh Debug-or-Release new-output-directory}"
output="${2:?An unused output directory is required}"
case "$configuration" in Debug|Release) ;; *) echo 'Expected Debug or Release' >&2; exit 2;; esac
case "$output" in /*) ;; *) echo 'Output must be an absolute path' >&2; exit 2;; esac
test ! -e "$output" || { echo 'Refusing to overwrite an existing delivery' >&2; exit 2; }
framework="$HOME/collabora-build/framework-derived/Build/Products/$configuration-iphoneos/CollaboraEditorSDK.framework"
test -s "$framework/CollaboraEditorSDK"
test -d "$framework/CollaboraResources.bundle"
test -s "$framework/CollaboraBuildConfig.json"
if grep -E '(^| )import (CollaboraRuntimeManager|ZIPFoundation)' "$framework"/Modules/CollaboraEditorSDK.swiftmodule/*.swiftinterface; then
  echo 'Internal Swift package dependency leaked into public interface' >&2
  exit 2
fi
mkdir -p "$output"
xcodebuild -create-xcframework -framework "$framework" -output "$output/CollaboraEditorSDK.xcframework"
python3 - "$output" "$configuration" <<'PY'
import hashlib, json, pathlib, sys
root = pathlib.Path(sys.argv[1])
files = []
for path in sorted((root / 'CollaboraEditorSDK.xcframework').rglob('*')):
    if path.is_symlink():
        raise SystemExit('Unexpected symlink: ' + str(path))
    if path.is_file():
        digest = hashlib.sha256()
        with path.open('rb') as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b''):
                digest.update(chunk)
        files.append({'path': path.relative_to(root).as_posix(), 'size': path.stat().st_size, 'sha256': digest.hexdigest()})
manifest = {'configuration': sys.argv[2], 'platform': 'ios', 'architectures': ['arm64'],
            'simulatorSupported': False, 'minimumOSVersion': '16.5',
            'deviceAcceptance': 'See DEVICE_ACCEPTANCE.md; packaging is not runtime validation', 'files': files}
(root / 'artifact-manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
print('Exported', len(files), 'files;', sum(item['size'] for item in files), 'bytes')
PY
