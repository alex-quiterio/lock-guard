#!/usr/bin/env bash
# Builds "build/Lock Guard.app" (release, ad-hoc signed).
# UNIVERSAL=1 builds for both Apple silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == 1 ]]; then ARCH_FLAGS=(--arch arm64 --arch x86_64); fi
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/LockGuard"

APP="build/Lock Guard.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Lock Guard"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns Support/arrr.wav Support/notify.applescript "$APP/Contents/Resources/"

# Sign with $SIGN_IDENTITY, else a "Local Code Signing" certificate if this Mac has one, else ad-hoc.
# A stable identity keeps macOS permissions (Accessibility, Local Network, Keychain) across rebuilds.
IDENTITY="${SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]] && security find-identity -v -p codesigning 2>/dev/null | grep -q '"Local Code Signing"'; then
  IDENTITY="Local Code Signing"
fi
codesign --force --options runtime --sign "${IDENTITY:--}" "$APP"
echo "Built $APP"
