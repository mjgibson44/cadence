#!/usr/bin/env python3
"""Check that what we are about to upload still carries its entitlements.

    ./tools/verify-entitlements.py ios   build/testflight/CadenceiOS
    ./tools/verify-entitlements.py macos build/testflight/Cadence

Why this exists: archiving with CODE_SIGNING_ALLOWED=NO strips the
entitlements out of the binary, and -exportArchive re-signs from whatever the
archive contains — so the export happily produces a correctly signed app with
none of its capabilities. The iOS build went to TestFlight without iCloud, and
macOS was rejected for "App sandbox not enabled" (90296).

Nothing about the signature looks wrong when this happens. `codesign --verify
--strict --deep` passes, the authority is right, the profile is embedded. Only
the entitlements say otherwise, so they are what gets checked here, against the
same .entitlements files the build reads.

Keys are compared, not values: the source uses build variables like
$(TeamIdentifierPrefix) that are expanded by the time they are signed in.
"""

import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile

# artifact glob -> {path inside the app bundle: source entitlements file}
TARGETS = {
    "ios": ("*.ipa", {"": "CadenceiOS.entitlements",
                      "PlugIns/CadenceWidgets.appex":
                          "CadenceWidgets/CadenceWidgets.entitlements"}),
    "macos": ("*.pkg", {"": "Cadence.entitlements",
                        "Contents/PlugIns/CadenceSafariExtension.appex":
                            "CadenceSafariExtension/CadenceSafariExtension.entitlements"}),
}


def signed_entitlements(bundle):
    raw = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", bundle],
                         capture_output=True).stdout
    if not raw:
        return {}
    try:
        return plistlib.loads(raw)
    except Exception:
        return {}


def unpack(platform, export_dir, workdir):
    pattern, _ = TARGETS[platform]
    found = [f for f in os.listdir(export_dir) if f.endswith(pattern.lstrip("*"))]
    if not found:
        sys.exit(f"No {pattern} in {export_dir}.")
    artifact = os.path.join(export_dir, found[0])
    if platform == "ios":
        subprocess.run(["unzip", "-q", artifact, "-d", workdir], check=True)
        payload = os.path.join(workdir, "Payload")
        return os.path.join(payload, os.listdir(payload)[0]), found[0]
    out = os.path.join(workdir, "expanded")
    subprocess.run(["pkgutil", "--expand-full", artifact, out],
                   check=True, capture_output=True)
    for root, dirs, _ in os.walk(out):
        for name in dirs:
            if name.endswith(".app"):
                return os.path.join(root, name), found[0]
    sys.exit(f"No .app inside {artifact}.")


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in TARGETS:
        sys.exit("usage: verify-entitlements.py [ios|macos] <export-dir>")
    platform, export_dir = sys.argv[1], sys.argv[2]
    _, expected = TARGETS[platform]

    workdir = tempfile.mkdtemp(prefix="entitlements-")
    try:
        app, artifact = unpack(platform, export_dir, workdir)
        problems = []
        for relative, source in expected.items():
            bundle = os.path.join(app, relative) if relative else app
            if not os.path.exists(bundle):
                problems.append(f"{relative or os.path.basename(app)}: not in the package")
                continue
            with open(source, "rb") as handle:
                wanted = plistlib.load(handle)
            got = signed_entitlements(bundle)
            missing = [k for k in wanted if k not in got]
            name = relative.split("/")[-1] or os.path.basename(app)
            if missing:
                problems.append(f"{name}: missing {', '.join(sorted(missing))}")
            else:
                print(f"  ✓ {name}: {len(wanted)} entitlements present")
        if problems:
            print(f"\n✗ {artifact} would ship without its capabilities:", file=sys.stderr)
            for problem in problems:
                print(f"    {problem}", file=sys.stderr)
            sys.exit(1)
    finally:
        shutil.rmtree(workdir, ignore_errors=True)


if __name__ == "__main__":
    main()
