#!/bin/zsh
# Builds the IPA, publishes a GitHub release for the app's current version,
# and adds that version to source.json (the AltStore source).
#
# Bump Version (and/or Build) in Xcode first. Then:
#   scripts/release.sh "What changed in this version"
# and merge the source.json change to main so AltStore sees it.
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

NOTES="${1:?Usage: scripts/release.sh \"release notes\"}"

scripts/build-ipa.sh
IPA="build/Recall.ipa"
PLIST=$(mktemp)
unzip -p "$IPA" Payload/Recall.app/Info.plist > "$PLIST"
VERSION=$(plutil -extract CFBundleShortVersionString raw "$PLIST")
BUILD=$(plutil -extract CFBundleVersion raw "$PLIST")
MIN_OS=$(plutil -extract MinimumOSVersion raw "$PLIST")
rm "$PLIST"
TAG="v$VERSION"

if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "Tag $TAG already exists. Bump the Version in Xcode first."
  exit 1
fi

gh release create "$TAG" "$IPA" --target main --title "Recall $VERSION" --notes "$NOTES"
git fetch -q --tags

python3 - "$VERSION" "$BUILD" "$MIN_OS" "$TAG" "$(stat -f%z "$IPA")" "$NOTES" <<'EOF'
import json, sys, datetime
version, build, min_os, tag, size, notes = sys.argv[1:]
with open("source.json") as f:
    source = json.load(f)
app = source["apps"][0]
app["versions"].insert(0, {
    "version": version,
    "buildVersion": build,
    "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "localizedDescription": notes,
    "downloadURL": f"https://github.com/dhimantsoni/Recall/releases/download/{tag}/Recall.ipa",
    "size": int(size),
    "minOSVersion": min_os,
})
with open("source.json", "w") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)
    f.write("\n")
EOF

echo "==> Released $TAG. source.json updated; merge it to main so AltStore picks it up."
