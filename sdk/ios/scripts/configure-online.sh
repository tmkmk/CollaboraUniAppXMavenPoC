#!/bin/bash
set -eu
source "$HOME/collabora-build/build-env.sh"
export PATH="$HOME/collabora-build/tools/make/4.4.1/libexec/gnubin:$HOME/collabora-build/tools/node-v20.20.2-darwin-arm64/bin:$HOME/collabora-build/venv/bin:$PATH"
cd "$HOME/collabora-build/src/online-6c172ae"
./autogen.sh
./configure --enable-iosapp --with-lo-builddir="$PWD/engine" \
  --with-app-name="Collabora Editor" --with-app-package-name=iso.app.UNIC1D9BB6 \
  --with-vendor=MacXiang --disable-branding
