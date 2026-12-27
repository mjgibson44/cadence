#!/usr/bin/env bash
# App Store screenshots, from the Debug build's made-up demo data
# (`ScreenshotDemo`, launched with -LanternDemo) — never your own.
#
#   tools/screenshots/make.sh [iphone|ipad|mac|all]
#
# Plain screenshots, numbered in upload order, at the sizes App Store Connect
# asks for — iPhone 6.9" 1320×2868, iPad 13" 2064×2752, Mac 2880×1800 — in
# AppStore/screenshots/<device>/, plus the unlock's review screenshot in
# AppStore/screenshots/in-app-purchase/.
#
# The Mac demo runs beside the real Lantern without touching its data: it's
# in memory, and counts as an isolated run (no iCloud, widgets or settings).
set -euo pipefail
cd "$(dirname "$0")/../.."

WHICH="${1:-all}"
ROOT=AppStore/screenshots
TOOLS=build/screenshot-tools
IPHONE_SIM="iPhone 18 Pro Max"
IPAD_SIM="iPad Pro 13-inch (M5)"
BUNDLE=com.mjgibson44.cadence

MOBILE_PAGES="day week month session planner"
# The Mac's Day Planner opens with its time field focused, so it's left out;
# its Now panel shows beside the day, week and month instead.
MAC_PAGES="day week month session"

mkdir -p "$TOOLS"
for tool in flatten winlist; do
    if [ ! -x "$TOOLS/$tool" ] || [ "tools/screenshots/$tool.swift" -nt "$TOOLS/$tool" ]; then
        swiftc -O "tools/screenshots/$tool.swift" -o "$TOOLS/$tool"
    fi
done

sim_udid() {
    xcrun simctl list devices available | grep -F "$1 (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/'
}

sim_shot() {  # udid page out [extra launch args]
    local udid=$1 page=$2 out=$3; shift 3
    xcrun simctl terminate "$udid" "$BUNDLE" 2>/dev/null || true
    xcrun simctl launch "$udid" "$BUNDLE" -LanternDemo -LanternDemoPage "$page" "$@" >/dev/null
    # The iPad can take longer than 7 seconds to draw a page the first time.
    sleep 10
    xcrun simctl io "$udid" screenshot "$TOOLS/shot.png" >/dev/null 2>&1
    "$TOOLS/flatten" "$TOOLS/shot.png" "$out"
}

capture_sim() {  # device simulator-name
    local device=$1 udid n=1; udid=$(sim_udid "$2")
    [ -n "$udid" ] || { echo "✗ No simulator named $2" >&2; exit 1; }
    xcrun simctl boot "$udid" 2>/dev/null || true
    xcrun simctl bootstatus "$udid" >/dev/null
    xcrun simctl install "$udid" build/screenshot-sim/Build/Products/Debug-iphonesimulator/Lantern.app
    xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiBars 3 \
        --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
    mkdir -p "$ROOT/$device"
    # A first launch after install can carry a "◀ <app>" back-link in the
    # status bar; one throwaway launch clears it.
    xcrun simctl launch "$udid" "$BUNDLE" -LanternDemo >/dev/null
    sleep 8
    for page in $MOBILE_PAGES; do
        sim_shot "$udid" "$page" "$ROOT/$device/$n-$page.png"
        n=$((n + 1))
    done
    if [ "$device" = iphone ]; then
        # As a new customer sees it: the fortnight free, the rest behind
        # the unlock.
        mkdir -p "$ROOT/in-app-purchase"
        sim_shot "$udid" habit "$ROOT/in-app-purchase/unlock-review.png" -LanternDemoLocked
    fi
    echo "✓ $device: $ROOT/$device"
}

if [ "$WHICH" = all ] || [ "$WHICH" = iphone ] || [ "$WHICH" = ipad ]; then
    xcodegen -q
    xcodebuild -project Cadence.xcodeproj -scheme CadenceiOS -configuration Debug \
        -destination 'generic/platform=iOS Simulator' -derivedDataPath build/screenshot-sim \
        build -quiet
    if [ "$WHICH" != ipad ]; then capture_sim iphone "$IPHONE_SIM"; fi
    if [ "$WHICH" != iphone ]; then capture_sim ipad "$IPAD_SIM"; fi
fi

if [ "$WHICH" = all ] || [ "$WHICH" = mac ]; then
    xcodegen -q
    xcodebuild -project Cadence.xcodeproj -scheme Cadence -configuration Debug \
        -derivedDataPath build/screenshot-mac -allowProvisioningUpdates build -quiet
    APP=build/screenshot-mac/Build/Products/Debug/Lantern.app
    mkdir -p "$ROOT/mac"
    n=1
    for page in $MAC_PAGES; do
        pkill -f "Lantern -LanternDemo" 2>/dev/null || true
        sleep 1
        # 1440×900 points is 2880×1800 pixels on a Retina display.
        # Left to itself, macOS takes the page's name for a file to open, and
        # the app starts without its window.
        open -n "$APP" --args -NSTreatUnknownArgumentsAsOpen NO \
            -LanternDemo -LanternDemoPage "$page" -LanternDemoWindow 1440x900
        sleep 5
        pid=$(pgrep -f "Lantern -LanternDemo")
        wid=$("$TOOLS/winlist" "$pid" | awk '$5=="Lantern" {print $1; exit}')
        screencapture -x -o -l "$wid" "$TOOLS/shot.png"
        "$TOOLS/flatten" "$TOOLS/shot.png" "$ROOT/mac/$n-$page.png"
        n=$((n + 1))
    done
    pkill -f "Lantern -LanternDemo" 2>/dev/null || true
    echo "✓ mac: $ROOT/mac"
fi
