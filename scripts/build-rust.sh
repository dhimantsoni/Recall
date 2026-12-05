#!/bin/zsh
# Builds Anki's Rust core for iOS (device + simulator) and packages it as
# Frameworks/RecallBridge.xcframework. Also regenerates the Swift method
# wrappers and protobuf models.
#
# Usage: scripts/build-rust.sh [debug|release]   (default: release)
set -euo pipefail

ROOT="${0:A:h:h}"
PROFILE="${1:-release}"
CARGO="${CARGO:-$HOME/.cargo/bin/cargo}"
export PATH="$HOME/.cargo/bin:$PATH"

cd "$ROOT/rust"

flag=()
[[ "$PROFILE" == release ]] && flag=(--release)

for target in aarch64-apple-ios aarch64-apple-ios-sim; do
  echo "==> cargo build $target ($PROFILE)"
  "$CARGO" build --lib --target "$target" "${flag[@]}"
done

echo "==> Generating Swift wrappers"
"$CARGO" run --quiet --bin gen-swift -- out/descriptors.bin "$ROOT/Recall/Generated/AnkiBackend+Methods.swift"
"$ROOT/scripts/gen-proto.sh"

echo "==> Packaging xcframework"
OUT="$ROOT/Frameworks/RecallBridge.xcframework"
rm -rf "$OUT"
mkdir -p "$ROOT/Frameworks"
xcodebuild -create-xcframework \
  -library "target/aarch64-apple-ios/$PROFILE/librecall_bridge.a" -headers "$ROOT/rust/include" \
  -library "target/aarch64-apple-ios-sim/$PROFILE/librecall_bridge.a" -headers "$ROOT/rust/include" \
  -output "$OUT"
echo "==> Done: $OUT"
