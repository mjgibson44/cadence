# Lantern — App Store releases

**1.0.0 (build 70) is live** on iOS and macOS since Dec 10, 2026:
https://apps.apple.com/ca/app/lantern-habits-day-planner/id6804880356.
App id `6804880356`, bundle id `com.mjgibson44.cadence`, primary locale en-CA,
one app record with an iOS and a macOS version.

## Shipping an update

1. Raise `MARKETING_VERSION` in `project.yml` (four targets). Apple closes a
   version number to new builds once it's released.
2. Update [listing.md](listing.md): description, What's New, review notes.
3. Retake the screenshots if the screens changed (see *Screenshots*).
4. Build and upload: merging to master runs the Release workflow, or run it by
   hand from Actions → Release on any branch.
5. In App Store Connect, create the new version on **both** platforms, fill in
   the listing, attach the build, then submit when Matt says so.

## Using the API

`tools/asc.py` signs App Store Connect requests with nothing but the standard
library. It needs:

```bash
export ASC_ISSUER_ID=34dbae5e-9667-46dc-92cb-908130bea771
```

The key is `~/.appstoreconnect/private_keys/AuthKey_Y522RRXDS5.p8`. From
Python:

```python
import sys; sys.path.insert(0, 'tools'); import asc
asc.call('GET', '/v1/apps/6804880356/appStoreVersions')
```

`asc.call` returns `None` and prints Apple's errors when a request fails.

## Screenshots

`tools/screenshots/make.sh [iphone|ipad|mac|all]` retakes every screenshot
from a Debug-only demo mode (`-LanternDemo`, `Cadence/Services/ScreenshotDemo.swift`)
on made-up data. It never touches real data, iCloud or widgets. Output goes
to `AppStore/screenshots/` (gitignored), numbered in upload order. Take them
in the afternoon, since the demo only shows what's happened "so far today".
`tools/screenshots/compose.py` then puts the headlines over them.
The Mac has to be unlocked and awake. Small previews of what's on the store are
in [store-screens](store-screens).
Uploading replaces nothing by itself: delete the old ones in App Store
Connect (or by API) before uploading a new set.

## Later: turning the $2 unlock on

The one-time unlock (`com.mjgibson44.cadence.unlock`) is built but switched
off. To sell it:

1. Register for **GST/HST** with the CRA (sole proprietor; free) to get a
   Business Number and an RT account. Apple's Canadian form GST506 needs both.
2. App Store Connect → Business: finish the **bank account** (Canadian
   routing number is `0` + 3-digit institution + 5-digit transit), the US tax
   form (W-8BEN) and the Canadian GST/HST form, so the **Paid Apps**
   agreement turns Active.
3. Create or confirm the in-app purchase in App Store Connect, with the
   review screenshot `AppStore/screenshots/in-app-purchase/unlock-review.png`
   (`make.sh iphone` makes it).
4. Decide whether people who downloaded the free 1.0 are grandfathered.
   `EarlyAccess` only exempts TestFlight/local builds and history older than
   the download, so 1.0 App Store users would otherwise see older days
   locked.
5. Set `HistoryWindow.sellsUnlock = true`, update the privacy policy's
   *Purchases* section, and reconsider the EU trader declaration.
