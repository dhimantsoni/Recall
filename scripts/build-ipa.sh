#!/bin/zsh
# Builds an unsigned Release .ipa for sideloading with AltStore/AltServer,
# which re-signs it with your Apple ID.
#
# Usage: scripts/build-ipa.sh      → build/Recall.ipa
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

[[ -d Frameworks/RecallBridge.xcframework ]] || scripts/build-rust.sh release

xcodebuild -project Recall.xcodeproj -scheme Recall -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/dd-device \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build | grep -E "error:|BUILD (SUCCEEDED|FAILED)" || true

APP="build/dd-device/Build/Products/Release-iphoneos/Recall.app"
[[ -d "$APP" ]] || { echo "Build failed: $APP missing"; exit 1; }

rm -rf build/ipa && mkdir -p build/ipa/Payload
cp -R "$APP" build/ipa/Payload/
(cd build/ipa && zip -qry ../Recall.ipa Payload)
rm -rf build/ipa
echo "==> build/Recall.ipa ($(du -h build/Recall.ipa | cut -f1))"
