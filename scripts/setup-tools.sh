#!/bin/zsh
# One-time setup on a fresh clone: Rust iOS targets, protoc, protoc-gen-swift.
set -euo pipefail

ROOT="${0:A:h:h}"
PROTOC_VERSION=31.1          # matches vendor/anki/build/ninja_gen/src/protobuf.rs
SWIFT_PROTOBUF_VERSION=1.42.1 # must match the package version in Recall.xcodeproj

cd "$ROOT"
git submodule update --init --recursive

if ! command -v rustup >/dev/null && [[ ! -x "$HOME/.cargo/bin/rustup" ]]; then
  echo "Install Rust first: https://rustup.rs"; exit 1
fi
"$HOME/.cargo/bin/rustup" target add aarch64-apple-ios aarch64-apple-ios-sim

mkdir -p tools
if [[ ! -x tools/protoc/bin/protoc ]]; then
  curl -sSfL -o tools/protoc.zip \
    "https://github.com/protocolbuffers/protobuf/releases/download/v$PROTOC_VERSION/protoc-$PROTOC_VERSION-osx-universal_binary.zip"
  unzip -qo tools/protoc.zip -d tools/protoc && rm tools/protoc.zip
fi

if [[ ! -x tools/protoc/bin/protoc-gen-swift ]]; then
  rm -rf tools/swift-protobuf-src
  git clone -q --depth 1 --branch "$SWIFT_PROTOBUF_VERSION" https://github.com/apple/swift-protobuf.git tools/swift-protobuf-src
  (cd tools/swift-protobuf-src && swift build -c release --product protoc-gen-swift)
  cp tools/swift-protobuf-src/.build/release/protoc-gen-swift tools/protoc/bin/
fi

echo "==> Tools ready. Next: scripts/build-rust.sh"
