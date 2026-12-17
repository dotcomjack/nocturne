#!/usr/bin/env bash
# █ dcj · dotcomjack.com · MIT
#
# Builds Nocturne and installs it to /Applications.
#
# Requires xcodegen (brew install xcodegen) and Xcode. The .xcodeproj is
# generated rather than committed, so there is no project file to merge-conflict.
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is required. Install it with: brew install xcodegen" >&2
  exit 1
fi

echo "==> Generating project"
xcodegen generate

echo "==> Building (Release)"
# Capture the real exit status. Piping into grep would report grep's status, so
# a failed build would sail through and install a stale binary while printing
# "Installed".
set +e
xcodebuild \
  -project Nocturne.xcodeproj \
  -scheme Nocturne \
  -configuration Release \
  -derivedDataPath build \
  build > build.log 2>&1
BUILD_STATUS=$?
set -e
grep -E "error:|BUILD" build.log || true
[ "$BUILD_STATUS" -eq 0 ] || { echo "BUILD FAILED, see build.log" >&2; exit 1; }

APP="build/Build/Products/Release/Nocturne.app"
if [ ! -x "$APP/Contents/MacOS/Nocturne" ]; then
  echo "Build did not produce an executable in $APP" >&2
  exit 1
fi

# Sign with the release identity when this Mac has it.
#
# macOS ties a configured Focus filter to the app's signing identity. An
# ad-hoc build installed over the Developer ID one launches with no filter at
# all, so Follow Focus silently stops working until the filter is set up again.
# Measured 2026-12-17: the ad-hoc build read FocusFilterMode(nil) with Do Not
# Disturb on, and the same build re-signed with the Developer ID read the
# configured mode at once.
IDENTITY="${SIGN_IDENTITY:-Developer ID Application}"
if security find-identity -v -p codesigning | grep -q "$IDENTITY"; then
  echo "==> Signing with $IDENTITY"
  codesign --force --timestamp --options=runtime --sign "$IDENTITY" "$APP"
  codesign --verify --deep --strict "$APP"
else
  echo "==> No $IDENTITY certificate, leaving the build ad-hoc signed." >&2
  echo "    A configured Focus filter will not reach this build." >&2
fi

echo "==> Installing to /Applications"
# Quit any running copy first so it restores the clock before being replaced.
pkill -x Nocturne 2>/dev/null || true
sleep 2

rm -rf /Applications/Nocturne.app
cp -R "$APP" /Applications/Nocturne.app

# Leave exactly one Nocturne registered with LaunchServices, the installed one.
#
# xcodebuild registers every product it builds, so each build leaves a second
# com.dcj.nocturne behind in build/. The App Intents registry (linkd) then
# resolves the bundle id to whichever copy it likes, and when that copy is not
# the one running it reports the Focus filter as missing: macOS answers "no
# filter" while the Focus is on, and Follow Focus turns the mode off. Measured
# 2026-12-17: linkd logged "Bundle com.dcj.nocturne exists, action
# NocturneFocusFilter is missing" with four stale registrations present.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "$PWD/$APP" 2>/dev/null || true
"$LSREGISTER" -f -R -trusted /Applications/Nocturne.app

echo
echo "Installed /Applications/Nocturne.app"
echo "Open it, then look for the clock icon in your menu bar."
echo
if ! codesign -dv /Applications/Nocturne.app 2>&1 | grep -q "TeamIdentifier=PPL4MU9B6A"; then
  echo "It is ad-hoc signed, so the first launch needs a right click and Open."
fi
