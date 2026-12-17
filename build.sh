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

# Sign with the release identity when this Mac has it, so a local build
# matches what ships (hardened runtime, Team ID PPL4MU9B6A).
#
# Observed 2026-12-17, cause NOT PROVEN: right after a build replaced the
# installed copy, the Focus filter read FocusFilterMode(nil) with Do Not
# Disturb on, and Follow Focus switched the mode off. It happened to both an
# ad-hoc and a Developer ID build, each time within about 90s of the bundle
# being replaced, while linkd re-indexed the app ("action NocturneFocusFilter
# is missing"). A relaunch once linkd had settled read the mode correctly.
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
# xcodebuild registers every product it builds, so each build otherwise leaves
# another com.dcj.nocturne behind in build/ (four were registered on
# 2026-12-17). Housekeeping: it did not by itself stop the nil read above.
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
