#!/bin/bash
set -eu
source "$HOME/collabora-build/build-env.sh"
export PATH="$HOME/collabora-build/tools/make/4.4.1/libexec/gnubin:$HOME/collabora-build/tools/make/4.4.1/bin:$HOME/collabora-build/tools/node-v20.20.2-darwin-arm64/bin:$HOME/collabora-build/venv/bin:$PATH"
export https_proxy=http://127.0.0.1:7897
export http_proxy=http://127.0.0.1:7897
cd "$HOME/collabora-build/src/online-6c172ae/engine"
node --version
python3 --version
if [ -e autogen.input ]; then
  echo 'autogen.input already exists; preserving existing configuration.'
else
  cat > autogen.input <<'CONFIG'
--with-distro=CPiOS
--disable-debug
--disable-dbgutil
--disable-symbols
--with-lang=en-US zh-CN
CONFIG
fi
# Configuration only; record disk requirements and errors before the long build.
./autogen.sh
