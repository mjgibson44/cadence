#!/usr/bin/env bash
# Build Release, replace /Applications/Lantern.app, and launch it.
#
# This is the build to look at: run.sh builds Debug into DerivedData, which is
# not what ends up in /Applications.
set -euo pipefail

cd "$(dirname "$0")"

PBX=Cadence.xcodeproj/project.pbxproj
if [ ! -f "$PBX" ] || [ project.yml -nt "$PBX" ] || [ -n "$(find Cadence CadenceSafariExtension -type f -newer "$PBX" -print -quit)" ]; then
    echo "→ Regenerating Xcode project..."
    xcodegen generate
fi

echo "→ Quitting any running Lantern..."
# By bundle id, so a copy still installed under the app's old name, Cadence,
# is quit too.
osascript -e 'tell application id "com.mjgibson44.cadence" to quit' 2>/dev/null || true
# Matched by path, not name: a copy in the Simulator or a test host is also
# called Lantern and isn't this script's to touch.
INSTALLED='^/Applications/(Lantern|Cadence)\.app/Contents/MacOS/'
for _ in $(seq 25); do
    pgrep -f "$INSTALLED" >/dev/null || break
    sleep 0.2
done
# The quit can go unanswered — and then `open` below just brings the old
# build back to the front, which looks exactly like the new one installing.
if pgrep -f "$INSTALLED" >/dev/null; then
    echo "→ Lantern didn't quit; stopping it..."
    pkill -TERM -f "$INSTALLED" || true
    for _ in $(seq 25); do
        pgrep -f "$INSTALLED" >/dev/null || break
        sleep 0.2
    done
    pkill -KILL -f "$INSTALLED" || true
fi

echo "→ Building Lantern (Release)..."
xcodebuild \
    -project Cadence.xcodeproj \
    -scheme Cadence \
    -configuration Release \
    -destination 'platform=macOS' \
    -allowProvisioningUpdates \
    -quiet \
    build

APP_PATH=$(xcodebuild \
    -project Cadence.xcodeproj \
    -scheme Cadence \
    -configuration Release \
    -showBuildSettings 2>/dev/null \
    | awk -F' = ' '/ BUILT_PRODUCTS_DIR =/{print $2}' \
    | head -n 1)/Lantern.app

if [ ! -d "$APP_PATH" ]; then
    echo "✗ Could not find built app at: $APP_PATH" >&2
    exit 1
fi

echo "→ Installing to /Applications..."
rm -rf /Applications/Lantern.app
# The app was called Cadence before; two copies would mean two of everything
# — login items, Safari extensions, menu bar icons.
rm -rf /Applications/Cadence.app
ditto "$APP_PATH" /Applications/Lantern.app
# ditto inherits the source bundle's mtime, so Finder would show a stale date.
touch /Applications/Lantern.app

# Safari lists one entry per app bundle it can see carrying the extension, and
# Xcode registers every build directory copy with LaunchServices. Three
# identical "Cadence Blocker" rows had accumulated in Safari's Extensions pane
# — one for /Applications, one for Debug, one for Release. Only the installed
# copy should be offered, so drop the rest.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
if [ -x "$LSREGISTER" ]; then
    "$LSREGISTER" -dump 2>/dev/null \
        | grep -oE "/[^ ]*(Cadence|Lantern)\.app" \
        | sort -u \
        | while read -r bundle; do
            case "$bundle" in
                /Applications/Lantern.app) continue ;;
            esac
            [ -d "$bundle/Contents/PlugIns/CadenceSafariExtension.appex" ] || continue
            echo "→ Unregistering duplicate extension host: $bundle"
            "$LSREGISTER" -u "$bundle" || true
        done
fi

echo "→ Launching /Applications/Lantern.app"
open /Applications/Lantern.app
