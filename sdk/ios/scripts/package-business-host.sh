#!/bin/bash
set -euo pipefail
if [ "$#" -ne 4 ]; then
  echo "Usage: package-business-host.sh HOST_DIR KEYCHAIN PASSWORD_FILE OUTPUT_IPA" >&2
  exit 2
fi
host="$1"
keychain="$2"
password_file="$3"
ipa="$4"
project="$host/HBuilder-Hello"
[ -f "$host/.collabora-acceptance.json" ] || { echo 'Host integration marker missing' >&2; exit 1; }
[ -d "$project/HBuilder-Hello.xcworkspace" ] || { echo 'Workspace missing' >&2; exit 1; }
[ -f "$keychain" ] && [ -f "$password_file" ] || { echo 'Signing inputs missing' >&2; exit 1; }
[ ! -e "$ipa" ] || { echo 'Output IPA already exists' >&2; exit 1; }
mkdir -p "$(dirname "$ipa")"
export GEM_HOME=/opt/homebrew/opt/cocoapods/libexec
export LANG=en_US.UTF-8
cd "$project"
/opt/homebrew/bin/pod install --no-repo-update
python3 - "$keychain" "$password_file" <<'PY'
from pathlib import Path
import subprocess
import sys
password = Path(sys.argv[2]).read_text().rstrip('\r\n')
subprocess.run(['security', 'unlock-keychain', '-p', password, sys.argv[1]], check=True, capture_output=True)
PY
# Both acceptance hosts use the same persistent version allocator.
script_dir=$(cd "$(dirname "$0")" && pwd)
allocator="$script_dir/../device-tools/allocate-acceptance-version.py"
[ -f "$allocator" ] || allocator="$script_dir/allocate-acceptance-version.py"
version=$(python3 "$allocator" classic "$host" "$HOME/collabora-build/acceptance-version.json")
read -r version_name version_code <<< "$version"
echo "Acceptance version: $version_name ($version_code)"
xcodebuild -workspace HBuilder-Hello.xcworkspace -scheme HBuilder -configuration Debug -sdk iphoneos \
  MARKETING_VERSION="$version_name" CURRENT_PROJECT_VERSION="$version_code" \
  IPHONEOS_DEPLOYMENT_TARGET=16.5 \
  -derivedDataPath "$host/DerivedData" build
app="$host/DerivedData/Build/Products/Debug-iphoneos/HBuilder.app"
[ -d "$app" ] || { echo 'Built app missing' >&2; exit 1; }
codesign --verify --deep --strict "$app"
[ -f "$app/embedded.mobileprovision" ] || { echo 'Development provisioning profile missing' >&2; exit 1; }
staging=$(mktemp -d "${TMPDIR:-/tmp}/collabora-ipa.XXXXXXXX")
trap 'rm -rf "$staging"' EXIT
mkdir "$staging/Payload"
ditto "$app" "$staging/Payload/HBuilder.app"
ditto --norsrc -c -k --keepParent "$staging/Payload" "$ipa"
echo "Debug IPA created: $ipa"
