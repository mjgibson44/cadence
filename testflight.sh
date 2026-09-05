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
# A CI run triggered by hand can ask for the build without the upload, which is
# the only way to exercise signing without consuming a build number.
ACTION="${TESTFLIGHT_ACTION:-upload}"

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

# The archive is signed with the distribution certificate and the App Store
# profiles directly, in the Distribution configuration, which carries a
# per-target PROVISIONING_PROFILE_SPECIFIER — the app and the Safari extension
# need different profiles, and a command-line setting would give them the same
# one.
#
# That leaves nothing for xcodebuild to ask Apple for, which is the point.
# Automatic signing wants a *development* identity to sign the archive, and on
# a bare CI keychain -allowProvisioningUpdates makes Apple mint a new
# development certificate on every run.
#
# What this must not do is skip signing. CODE_SIGNING_ALLOWED=NO stops the
# minting too, but it strips the entitlements out of the binary and the export
# re-signs from what the archive holds: build 29 shipped to TestFlight with no
# iCloud, and macOS was rejected for "App sandbox not enabled" (90296).
CONFIGURATION=Distribution
ARCHIVE_SIGNING=()

# Settled before the archive, because the number is stamped into it. Needs the
# credentials above: it reads what App Store Connect has already accepted.
BUILD="${2:-$(./tools/next-build-number.py)}"

echo "→ Regenerating Xcode project..."
xcodegen generate >/dev/null

# The export signs manually, which means naming profiles that have to exist on
# this machine. On a fresh CI runner none do, so ensure-profiles.py creates or
# repairs them and prints the bundle-id-to-name map ExportOptions needs.
profiles_xml() {
    local platform="$1" mapping bundle name
    mapping="$(./tools/ensure-profiles.py "$platform")"
    printf '    <key>provisioningProfiles</key>\n    <dict>\n'
    while IFS='=' read -r bundle name; do
        [ -n "$bundle" ] || continue
        printf '        <key>%s</key>\n        <string>%s</string>\n' "$bundle" "$name"
    done <<< "$mapping"
    printf '    </dict>'
}

# $1 scheme  $2 sdk destination  $3 altool platform  $4 artifact glob
distribute() {
    local scheme="$1" destination="$2" altool_platform="$3" artifact="$4" extra
    local archive="$OUT/$scheme.xcarchive"
    local export_dir="$OUT/$scheme"

    # Ahead of the archive: a missing certificate should fail in seconds, not
    # after a full build, and an installed profile is one less thing automatic
    # signing has to go and ask Apple for.
    echo "→ [$scheme] Ensuring App Store profiles..."
    extra="$(profiles_xml "$altool_platform")"
    if [ "$altool_platform" = "macos" ]; then
        # The Mac App Store wants the .pkg signed by the installer certificate,
        # which is a different one from the app's.
        extra="    <key>installerSigningCertificate</key>
    <string>3rd Party Mac Developer Installer</string>
$extra"
    fi

    echo "→ [$scheme] Archiving (build $BUILD)..."
    rm -rf "$archive" "$export_dir"
    xcodebuild \
        -project Cadence.xcodeproj \
        -scheme "$scheme" \
        -configuration "$CONFIGURATION" \
        -destination "$destination" \
        -archivePath "$archive" \
        CURRENT_PROJECT_VERSION="$BUILD" \
        ${ARCHIVE_SIGNING[@]+"${ARCHIVE_SIGNING[@]}"} \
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

    # A correctly signed app with no entitlements looks fine to codesign and to
    # the eye. Only this catches it, so it runs before anything can be uploaded.
    echo "→ [$scheme] Verifying entitlements survived the re-sign..."
    ./tools/verify-entitlements.py "$altool_platform" "$export_dir"

    local file
    file=$(ls "$export_dir"/$artifact | head -n 1)

    if [ "$ACTION" != "upload" ]; then
        echo "✓ [$scheme] Built $(basename "$file"); not uploading (TESTFLIGHT_ACTION=$ACTION)."
        return 0
    fi

    echo "→ [$scheme] Validating $(basename "$file")..."
    xcrun altool --validate-app -f "$file" -t "$altool_platform" \
        --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"

    echo "→ [$scheme] Uploading to App Store Connect..."
    xcrun altool --upload-app -f "$file" -t "$altool_platform" \
        --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"

    echo "✓ [$scheme] Uploaded. Processing takes ~5-15 min before it appears in TestFlight."
}

mkdir -p "$OUT"

case "$PLATFORM" in
    ios)  distribute CadenceiOS "generic/platform=iOS"   ios    "*.ipa" ;;
    mac)  distribute Cadence    "generic/platform=macOS" macos  "*.pkg" ;;
    both)
        distribute CadenceiOS "generic/platform=iOS"   ios   "*.ipa"
        distribute Cadence    "generic/platform=macOS" macos "*.pkg"
        ;;
    *)
        echo "✗ Unknown platform '$PLATFORM' (expected: ios, mac, both)" >&2
        exit 1
        ;;
esac
