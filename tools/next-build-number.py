#!/usr/bin/env python3
"""Print the build number for the next upload.

The commit count is the obvious source and it is what this started as, but it
goes *backwards* over a squash merge: a branch of six commits becomes one on
master. App Store Connect rejects a build number it has already seen, and the
failure lands after a full archive and export.

So: the commit count, raised past anything App Store Connect already holds.
Both platforms share the sequence, which costs nothing but keeps a build number
meaning one thing rather than two.
"""

import subprocess
import sys

import asc

BUNDLE_ID = "com.mjgibson44.cadence"


def commit_count():
    return int(subprocess.run(["git", "rev-list", "--count", "HEAD"],
                              capture_output=True, text=True, check=True).stdout.strip())


def highest_accepted():
    found = asc.call("GET", f"/v1/apps?filter[bundleId]={BUNDLE_ID}")
    apps = (found or {}).get("data", [])
    if not apps:
        # No app record yet, or the key cannot see it. The commit count alone
        # is still a legal first build number.
        print(f"No app record for {BUNDLE_ID}; using the commit count alone.", file=sys.stderr)
        return 0
    highest = 0
    for build in asc.pages(f"/v1/apps/{apps[0]['id']}/builds?limit=200"):
        try:
            highest = max(highest, int(build["attributes"].get("version", "0")))
        except (TypeError, ValueError):
            continue
    return highest


def main():
    print(max(commit_count(), highest_accepted() + 1))


if __name__ == "__main__":
    main()
