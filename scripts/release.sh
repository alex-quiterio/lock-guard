#!/usr/bin/env bash
# Builds a universal "Lock Guard.app", zips it and publishes a GitHub release.
# The download page links to releases/latest/download/Lock-Guard.zip, so the
# asset name must stay "Lock-Guard.zip".
#   ./scripts/release.sh          # tag from Info.plist, e.g. v1.0
#   ./scripts/release.sh --draft  # extra flags go to `gh release create`
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Support/Info.plist)
TAG="v$VERSION"

UNIVERSAL=1 ./scripts/bundle.sh
rm -f build/Lock-Guard.zip
ditto -c -k --keepParent "build/Lock Guard.app" build/Lock-Guard.zip
echo "Zipped build/Lock-Guard.zip ($(du -h build/Lock-Guard.zip | cut -f1))"

gh release create "$TAG" build/Lock-Guard.zip \
  --title "Lock Guard $VERSION" \
  --notes "Download **Lock-Guard.zip**, unzip it and drag Lock Guard to Applications. Needs macOS 14 or later, Apple silicon or Intel. See the README for the first-launch steps." \
  "$@"
