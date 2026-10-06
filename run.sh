#!/usr/bin/env bash
# Build the latest Lantern and launch it. Quits any running instance first.
set -euo pipefail

cd "$(dirname "$0")"

# Regenerate Xcode project if project.yml or any source file is newer than
# the .pbxproj (so new files added on disk get picked up).
PBX=Cadence.xcodeproj/project.pbxproj
NEEDS_REGEN=0
if [ ! -f "$PBX" ] || [ project.yml -nt "$PBX" ]; then
    NEEDS_REGEN=1
elif [ -n "$(find Cadence -type f -newer "$PBX" -print -quit)" ]; then
    NEEDS_REGEN=1
fi
if [ "$NEEDS_REGEN" = "1" ]; then
    echo "→ Regenerating Xcode project..."
    xcodegen generate
fi

echo "→ Quitting any running Lantern..."
# By bundle id, so a copy still installed under the app's old name, Cadence,
# is quit too.
osascript -e 'tell application id "com.mjgibson44.cadence" to quit' 2>/dev/null || true
# Give it a moment to exit cleanly.
for _ in 1 2 3 4 5; do
    pgrep -x Lantern >/dev/null || pgrep -x Cadence >/dev/null || break
    sleep 0.2
done

echo "→ Building Lantern (Debug)..."
xcodebuild \
    -project Cadence.xcodeproj \
    -scheme Cadence \
    -configuration Debug \
    -destination 'platform=macOS' \
    -quiet \
    build

APP_PATH=$(xcodebuild \
    -project Cadence.xcodeproj \
    -scheme Cadence \
    -configuration Debug \
    -showBuildSettings 2>/dev/null \
    | awk -F' = ' '/ BUILT_PRODUCTS_DIR =/{print $2}' \
    | head -n 1)/Lantern.app

if [ ! -d "$APP_PATH" ]; then
    echo "✗ Could not find built app at: $APP_PATH" >&2
    exit 1
fi

echo "→ Launching $APP_PATH"
open "$APP_PATH"
