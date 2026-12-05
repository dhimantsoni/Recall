#!/bin/bash
# Fetches MathJax 3 (the version desktop Anki bundles) from npm and copies the
# single-file TeX→SVG build into the app bundle. The copied file is committed,
# so this only needs rerunning to bump MathJax.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=3.2.2
WORK=tools/mathjax
rm -rf "$WORK" && mkdir -p "$WORK"
(cd "$WORK" && npm pack --silent "mathjax@$VERSION" >/dev/null && tar xzf "mathjax-$VERSION.tgz")

mkdir -p Recall/Resources/MathJax
cp "$WORK/package/es5/tex-svg-full.js" Recall/Resources/MathJax/tex-svg-full.js
cp "$WORK/package/LICENSE" Recall/Resources/MathJax/MathJax-LICENSE.txt
echo "MathJax $VERSION → Recall/Resources/MathJax/"
