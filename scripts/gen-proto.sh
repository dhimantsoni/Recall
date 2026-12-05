#!/bin/zsh
# Generates SwiftProtobuf models from Anki's .proto files into Recall/Generated/Proto.
set -euo pipefail

ROOT="${0:A:h:h}"
PROTO_DIR="$ROOT/vendor/anki/proto"
OUT="$ROOT/Recall/Generated/Proto"
PROTOC="$ROOT/tools/protoc/bin/protoc"

rm -rf "$OUT"
mkdir -p "$OUT"
"$PROTOC" \
  --plugin=protoc-gen-swift="$ROOT/tools/protoc/bin/protoc-gen-swift" \
  --swift_out="$OUT" \
  --swift_opt=Visibility=Internal \
  --swift_opt=FileNaming=PathToUnderscores \
  -I "$PROTO_DIR" \
  "$PROTO_DIR"/anki/*.proto
echo "==> Generated $(ls "$OUT" | wc -l | tr -d ' ') proto files"
