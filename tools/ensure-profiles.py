#!/usr/bin/env python3
"""Make sure Cadence's App Store provisioning profiles exist, are paired with
the distribution certificate in this machine's keychain, and are installed
where Xcode looks for them.

    ./tools/ensure-profiles.py ios
    ./tools/ensure-profiles.py macos

Why this exists: `xcodebuild -exportArchive` under *automatic* signing with an
App Store Connect API key reaches for Apple's cloud-managed distribution
certificate and gives up — "Cloud signing permission error" — when the key is
not allowed one. Ours is not. It then looks for an App Store profile to fall
back on and finds none, because Xcode never made one, and the export dies.

So the export signs manually instead, against the certificate already in the
keychain and the profiles this script guarantees. Re-runnable: a profile that
is ACTIVE and carries the right certificate is left alone, and anything stale,
revoked, or bound to a certificate we cannot sign with is replaced. That makes
a fresh CI runner and a laptop the same case.
"""

import base64
import hashlib
import os
import subprocess
import sys
import urllib.parse

import asc

MAIN_BUNDLE = "com.mjgibson44.cadence"
# The Mac app embeds the Safari extension and the iOS app embeds the widgets.
# Every embedded bundle needs its own profile or the export refuses to sign it.
SAFARI_BUNDLE = "com.mjgibson44.cadence.SafariExtension"
WIDGETS_BUNDLE = "com.mjgibson44.cadence.widgets"

PROFILES = {
    "ios": [("Cadence iOS App Store", MAIN_BUNDLE, "IOS_APP_STORE"),
            ("Cadence Widgets App Store", WIDGETS_BUNDLE, "IOS_APP_STORE")],
    "macos": [("Cadence Mac App Store", MAIN_BUNDLE, "MAC_APP_STORE"),
              ("Cadence Safari Ext Mac App Store", SAFARI_BUNDLE, "MAC_APP_STORE")],
}

# App Groups is not a capability this script can turn on: the App Store Connect
# API exposes bundle ids and profiles but not app groups, so the group itself
# and its assignment to an App ID are a one-time step in the developer portal.
# Checked rather than assumed, because the failure otherwise arrives as a
# signing error with nothing in it about app groups.
APP_GROUP = "group.com.mjgibson44.cadence"
NEEDS_APP_GROUP = {MAIN_BUNDLE, WIDGETS_BUNDLE}

# Xcode 16 reads the second; older tooling reads the first. Both are cheap.
INSTALL_DIRS = [
    os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles"),
    os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
]


def identity_fingerprints(policy=None):
    """SHA-1s of the signing identities in the keychain, as `security` prints
    them — our only handle on which certificate this machine can sign with."""
    command = ["security", "find-identity", "-v"]
    if policy:
        command += ["-p", policy]
    found = set()
    for line in subprocess.run(command, capture_output=True, text=True).stdout.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[0].endswith(")") and len(parts[1]) == 40:
            found.add(parts[1].upper())
    return found


def distribution_certificate():
    """The App Store Connect id of the distribution certificate whose private
    key is here. A team may hold three; only one we can sign with is any use."""
    local = identity_fingerprints("codesigning")
    seen = []
    for item in asc.pages("/v1/certificates?filter[certificateType]=DISTRIBUTION&limit=200"):
        der = base64.b64decode(item["attributes"]["certificateContent"])
        fingerprint = hashlib.sha1(der).hexdigest().upper()
        seen.append((item["attributes"].get("displayName", "?"), fingerprint))
        if fingerprint in local:
            return item["id"]
    print("No distribution certificate in the keychain matches one in the team.", file=sys.stderr)
    for name, fingerprint in seen:
        print(f"  team:     {name} {fingerprint}", file=sys.stderr)
    print(f"  keychain: {sorted(local) or 'none'}", file=sys.stderr)
    sys.exit(1)


def require_installer_certificate():
    """The Mac App Store wants a .pkg signed by the installer certificate,
    which is a separate one from the app's — and a separate way to fail."""
    listed = subprocess.run(["security", "find-identity", "-v"],
                            capture_output=True, text=True).stdout
    if "3rd Party Mac Developer Installer" not in listed:
        sys.exit("No '3rd Party Mac Developer Installer' identity in the keychain. "
                 "The macOS .pkg cannot be signed without it.")


def bundle_identifier(identifier, platform):
    """The bundle id's resource id, registering it if the team hasn't got it."""
    found = asc.call("GET", f"/v1/bundleIds?filter[identifier]={urllib.parse.quote(identifier)}")
    for item in (found or {}).get("data", []):
        if item["attributes"].get("identifier") == identifier:
            return item["id"]
    made = asc.call("POST", "/v1/bundleIds", {
        "data": {"type": "bundleIds",
                 "attributes": {"identifier": identifier,
                                "name": identifier.replace(".", " "),
                                "platform": platform}}})
    if not made:
        sys.exit(f"Could not register the bundle id {identifier}.")
    print(f"  + registered bundle id {identifier}", file=sys.stderr)
    return made["data"]["id"]


def enabled_capabilities(bundle_id):
    """The capability types switched on for an App ID. This relationship
    rejects `limit` outright, and a failed read must not pass for "none on" —
    that once sent the script off to enable a capability that already was."""
    found = asc.call("GET", f"/v1/bundleIds/{bundle_id}/bundleIdCapabilities")
    if found is None:
        sys.exit(f"Could not read the capabilities of bundle id {bundle_id}.")
    return {item["attributes"].get("capabilityType") for item in found.get("data", [])}


def warn_if_app_group_missing(identifier, bundle_id):
    """The snapshot and the tick queue both live in the app group. An App ID
    without the capability still produces a profile, and the build then fails
    at signing with a message that never mentions app groups."""
    if identifier not in NEEDS_APP_GROUP:
        return
    if "APP_GROUPS" in enabled_capabilities(bundle_id):
        return
    print(f"  ! {identifier} has no App Groups capability.", file=sys.stderr)
    print(f"    developer.apple.com → Identifiers → {identifier} → App Groups,", file=sys.stderr)
    print(f"    and assign {APP_GROUP}. The widgets read nothing without it.", file=sys.stderr)


# Capabilities the iOS entitlements need on the App ID, with the name the
# developer portal shows for each. The API reports these but cannot switch
# them on — POST /v1/bundleIdCapabilities rejects USERNOTIFICATIONS_TIMESENSITIVE
# as an unknown type — so a missing one is a one-time step in the portal.
# Turning one on invalidates the profiles already made for that App ID, which
# `ensure` then replaces.
REQUIRED_CAPABILITIES = {
    # The day's reminders on the phone, through a Focus that allows them.
    MAIN_BUNDLE: {"USERNOTIFICATIONS_TIMESENSITIVE": "Time Sensitive Notifications"},
}


def require_capabilities(identifier, bundle_id, platform):
    if platform != "IOS":
        return
    wanted = REQUIRED_CAPABILITIES.get(identifier, {})
    if not wanted:
        return
    missing = [label for capability, label in wanted.items()
               if capability not in enabled_capabilities(bundle_id)]
    if missing:
        sys.exit(f"{identifier} is missing {', '.join(missing)}. Turn it on at "
                 f"developer.apple.com → Identifiers → {identifier}, then run this again.")


def related_ids(profile_id, relationship):
    found = asc.call("GET", f"/v1/profiles/{profile_id}/relationships/{relationship}")
    data = (found or {}).get("data")
    if isinstance(data, list):
        return {item["id"] for item in data}
    return {data["id"]} if data else set()


def usable(profile, certificate_id, bundle_id):
    if profile["attributes"].get("profileState") != "ACTIVE":
        return False
    return (certificate_id in related_ids(profile["id"], "certificates")
            and bundle_id in related_ids(profile["id"], "bundleId"))


def ensure(name, identifier, profile_type, certificate_id, platform):
    bundle_id = bundle_identifier(identifier, platform)
    warn_if_app_group_missing(identifier, bundle_id)
    require_capabilities(identifier, bundle_id, platform)
    query = (f"/v1/profiles?filter[profileType]={profile_type}"
             f"&filter[name]={urllib.parse.quote(name)}&limit=200")
    for candidate in list(asc.pages(query)):
        if usable(candidate, certificate_id, bundle_id):
            print(f"  = {name}", file=sys.stderr)
            return candidate
        state = candidate["attributes"].get("profileState")
        print(f"  - replacing \"{name}\" ({state})", file=sys.stderr)
        asc.call("DELETE", f"/v1/profiles/{candidate['id']}")

    made = asc.call("POST", "/v1/profiles", {
        "data": {"type": "profiles",
                 "attributes": {"name": name, "profileType": profile_type},
                 "relationships": {
                     "bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
                     "certificates": {"data": [{"type": "certificates", "id": certificate_id}]}}}})
    if not made:
        sys.exit(f"Apple refused to create the profile \"{name}\".")
    print(f"  + {name}", file=sys.stderr)
    return made["data"]


def install(profile):
    content = base64.b64decode(profile["attributes"]["profileContent"])
    # macOS profiles carry a different extension, and Xcode is fussy about it.
    suffix = "provisionprofile" if profile["attributes"]["profileType"].startswith("MAC") \
        else "mobileprovision"
    name = f"{profile['attributes']['uuid']}.{suffix}"
    for directory in INSTALL_DIRS:
        os.makedirs(directory, exist_ok=True)
        path = os.path.join(directory, name)
        with open(path, "wb") as handle:
            handle.write(content)
        os.chmod(path, 0o600)


def main():
    platform = sys.argv[1] if len(sys.argv) > 1 else "ios"
    if platform not in PROFILES:
        sys.exit("usage: ensure-profiles.py [ios|macos]")
    if platform == "macos":
        require_installer_certificate()
    certificate_id = distribution_certificate()
    for name, identifier, profile_type in PROFILES[platform]:
        install(ensure(name, identifier, profile_type, certificate_id,
                       "MAC_OS" if platform == "macos" else "IOS"))
        # stdout is the bundle-id-to-profile-name map testflight.sh turns into
        # ExportOptions; progress goes to stderr so the two never mix.
        print(f"{identifier}={name}")


if __name__ == "__main__":
    main()
