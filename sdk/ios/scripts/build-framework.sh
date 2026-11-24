#!/bin/bash
set -eu
source "$HOME/collabora-build/build-env.sh"
export GEM_HOME=/opt/homebrew/opt/cocoapods/libexec
root="$HOME/collabora-build"
test -s "$root/src/online-6c172ae/engine/workdir/CustomTarget/ios/ios-all-static-libs.list"
/opt/homebrew/opt/ruby/bin/ruby "$root/attach-framework-resources.rb"
cd "$root/src/online-6c172ae/ios"
xcodebuild -project Mobile.xcodeproj -scheme CollaboraEditorSDK \
  -configuration "${1:-Debug}" -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$root/framework-derived" CODE_SIGNING_ALLOWED=NO build
# The signed device app embeds this framework. No simulator support is implied.
test -s "$root/framework-derived/Build/Products/${1:-Debug}-iphoneos/CollaboraEditorSDK.framework/CollaboraEditorSDK"
