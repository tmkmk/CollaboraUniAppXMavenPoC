#!/bin/bash
set -eu
source "$HOME/collabora-build/build-env.sh"
export PATH="$HOME/collabora-build/tools/make/4.4.1/libexec/gnubin:$HOME/collabora-build/tools/node-v20.20.2-darwin-arm64/bin:$HOME/collabora-build/venv/bin:$PATH"
cd "$HOME/collabora-build/src/online-6c172ae"
# Keep the native save barrier available after JavaScript minification.
python3 "$HOME/collabora-build/patch-web-host.py" "$PWD"
# The upstream esbuild-wasm 0.28.2 crashes inside this Node/V8 host. Use the
# same version's verified native executable, without altering bundled sources.
python3 - <<'PY'
from pathlib import Path
p = Path('browser/Makefile')
s = p.read_text()
binary = Path.home() / 'collabora-build/tools/esbuild-0.28.2/package/bin/esbuild'
if not binary.is_file():
    raise SystemExit('Verified native esbuild is missing')
s = s.replace('$(NODE) node_modules/esbuild-wasm/bin/esbuild', str(binary))
p.write_text(s)
PY
make -j2
