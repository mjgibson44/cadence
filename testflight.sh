#!/usr/bin/env bash
# Archive, sign and upload Cadence to TestFlight.
#
#   ./testflight.sh [ios|mac|both] [build-number]
#
# Auth: App Store Connect API key. The .p8 lives in
# ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8 (already in place).
# The issuer ID is a UUID from App Store Connect → Users and Access →
# Integrations → App Store Connect API. Export it once:
#
#   export ASC_ISSUER_ID=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
set -euo pipefail

cd "$(dirname "$0")"

PLATFORM="${1:-both}"
# Build numbers must strictly increase per upload. The commit count is
# monotonic and reproducible, so it beats hand-editing project.yml.
BUILD="${2:-$(git rev-list --count HEAD)}"

ASC_KEY_ID="${ASC_KEY_ID:-Y522RRXDS5}"
ASC_KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8"
TEAM_ID="YP8F3MJ2Y3"
OUT="build/testflight"

if [ -z "${ASC_ISSUER_ID:-}" ]; then
    echo "✗ ASC_ISSUER_ID is not set." >&2
    echo "  Get it from App Store Connect → Users and Access → Integrations →" >&2
    echo "  App Store Connect API (the 'Issuer ID' above the key table)." >&2
    exit 1
fi

if [ ! -f "$ASC_KEY_PATH" ]; then
    echo "✗ No API key at $ASC_KEY_PATH" >&2
    exit 1
fi

# xcodebuild needs the same API key the upload uses: signing is automatic, so
# it has to talk to App Store Connect to fetch the distribution certificate and
# regenerate the App Store profiles. Without these it fails with "No Accounts".
AUTH=(
    -allowProvisioningUpdates
    -authenticationKeyPath "$ASC_KEY_PATH"
    -authenticationKeyID "$ASC_KEY_ID"
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
)

echo "→ Regenerating Xcode project..."
xcodegen generate >/dev/null

# $1 scheme  $2 sdk destination  $3 altool platform  $4 artifact glob
# $5 extra ExportOptions keys (profile map, and the installer cert for macOS)
distribute() {
    local scheme="$1" destination="$2" altool_platform="$3" artifact="$4" extra="$5"
    local archive="$OUT/$scheme.xcarchive"
    local export_dir="$OUT/$scheme"

    echo "→ [$scheme] Archiving (build $BUILD)..."
    rm -rf "$archive" "$export_dir"
    xcodebuild \
        -project Cadence.xcodeproj \
        -scheme "$scheme" \
        -configuration Release \
        -destination "$destination" \
        -archivePath "$archive" \
        CURRENT_PROJECT_VERSION="$BUILD" \
        "${AUTH[@]}" \
        -quiet \
        archive

    echo "→ [$scheme] Exporting for App Store..."
    cat > "$OUT/ExportOptions-$scheme.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>destination</key>
    <string>export</string>
    <key>teamID</key>
    <string>$TEAM_ID</string>
    <key>signingStyle</key>
    <string>manual</string>
    <key>signingCertificate</key>
    <string>Apple Distribution</string>
$extra
    <key>uploadSymbols</key>
    <true/>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
</dict>
</plist>
PLIST
    xcodebuild -exportArchive \
        -archivePath "$archive" \
        -exportPath "$export_dir" \
        -exportOptionsPlist "$OUT/ExportOptions-$scheme.plist"

    local file
    file=$(ls "$export_dir"/$artifact | head -n 1)

    echo "→ [$scheme] Validating $(basename "$file")..."
    xcrun altool --validate-app -f "$file" -t "$altool_platform" \
        --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"

    echo "→ [$scheme] Uploading to App Store Connect..."
    xcrun altool --upload-app -f "$file" -t "$altool_platform" \
        --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"

    echo "✓ [$scheme] Uploaded. Processing takes ~5-15 min before it appears in TestFlight."
}

mkdir -p "$OUT"

IOS_EXTRA="    <key>provisioningProfiles</key>
    <dict>
        <key>com.mjgibson44.cadence</key>
        <string>Cadence iOS App Store</string>
    </dict>"

# The Mac app embeds the Safari extension, so that bundle needs its own
# profile, and the Mac App Store wants a .pkg signed by the installer cert.
MAC_EXTRA="    <key>installerSigningCertificate</key>
    <string>3rd Party Mac Developer Installer</string>
    <key>provisioningProfiles</key>
    <dict>
        <key>com.mjgibson44.cadence</key>
        <string>Cadence Mac App Store</string>
        <key>com.mjgibson44.cadence.SafariExtension</key>
        <string>Cadence Safari Ext Mac App Store</string>
    </dict>"

case "$PLATFORM" in
    ios)  distribute CadenceiOS "generic/platform=iOS"   ios    "*.ipa" "$IOS_EXTRA" ;;
    mac)  distribute Cadence    "generic/platform=macOS" macos  "*.pkg" "$MAC_EXTRA" ;;
    both)
        distribute CadenceiOS "generic/platform=iOS"   ios   "*.ipa" "$IOS_EXTRA"
        distribute Cadence    "generic/platform=macOS" macos "*.pkg" "$MAC_EXTRA"
        ;;
    *)
        echo "✗ Unknown platform '$PLATFORM' (expected: ios, mac, both)" >&2
        exit 1
        ;;
esac
