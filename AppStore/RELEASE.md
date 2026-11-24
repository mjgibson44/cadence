# Lantern 1.0.0 — what's left for the App Store release

Status as of **Nov 24, 2026**. Pick up from **Still to do**. Tick things off
here as they're done, and delete this file once 1.0.0 is live.

## Where things stand

- **App Store Connect app:** "Lantern: Habits & Day Planner", app id
  `6804880356`, bundle id `com.mjgibson44.cadence`, primary locale en-CA.
  One app record with an **iOS** version and a **macOS** version, both
  `1.0.0`, both *Prepare for Submission*.
- **Code:** everything for 1.0 merged in PR #57 (squashed into master as
  `df89d54`). Merging it started the Release workflow (run `45482131174`),
  which builds both platforms and uploads them to TestFlight.
- **Paywall:** off for 1.0 (`HistoryWindow.sellsUnlock = false`). The app is
  free with no in-app purchase. See *Later* below.

### Already done in App Store Connect (via the API)

- Versions renamed `1.0` → `1.0.0` to match the builds' marketing version.
- Copyright "2026 Matt Gibson".
- Description, keywords and promotional text. The source of truth is
  [listing.md](listing.md); the Mac description leaves out widgets and Live
  Activities.
- URLs:
  - Support: https://www.mjgibson.com/lantern/
  - Marketing: https://www.mjgibson.com/?open=p:cadence
  - Privacy policy: https://www.mjgibson.com/lantern/privacy/
- Categories: Productivity, with Health & Fitness secondary.
- Age rating questionnaire: everything "none" / "no" (4+). "Health or
  wellness topics" was answered **no**; revisit if that seems wrong.
- Content rights: doesn't use third-party content.
- Price: **Free** (base territory USA).
- Screenshots: 7 iPhone 6.9" (`APP_IPHONE_67`), 7 iPad 13"
  (`APP_IPAD_PRO_3GEN_129`) and 6 Mac (`APP_DESKTOP`), all processed.

### Website (mjgibson.com)

The support and privacy pages are live. They're static HTML in the
`mjgibson44/portfolio` repo under `public/lantern/`. That site is React +
Vite on Cloudflare Pages: merging to `main` deploys, and PRs get a
`*.portfolio-1gw.pages.dev` preview. Projects open with `?open=p:<id>`, not
the old `#/p/` hash route. The public contact email is `mjgibson44@gmail.com`.

## Still to do

1. **Check the Release workflow finished.**
   `gh run view 45482131174 -R mjgibson44/cadence`. If it failed, see
   `testflight.sh` and the TestFlight-signing notes; it can be re-run by hand
   from Actions → Release → Run workflow. A docs-only change under
   `AppStore/` doesn't trigger it.
2. **Attach the new build to each version.** The builds appear in App Store
   Connect a few minutes after upload (processing). In the web UI: open the
   version → Build → choose the newest `1.0.0 (N)`, once for iOS and once for
   macOS. Or by API (see *Using the API*): `PATCH
   /v1/appStoreVersions/{id}/relationships/build` with the build's id. Use
   only builds newer than 59, which predate #57.
3. **App Review contact.** On each version, under App Review Information,
   add a **phone number**. The API refuses review details without one, so
   none are saved yet. Name: Matt Gibson, email: mjgibson44@gmail.com, no
   sign-in required. Paste the notes from the *Review notes* section of
   [listing.md](listing.md).
4. **App Privacy.** App Store Connect → App Privacy → Get Started → **Data
   Not Collected**, then Publish. There's no API for this. It matches the
   privacy manifest (`Cadence/Resources/PrivacyInfo.xcprivacy`) and the
   privacy policy.
5. **EU Digital Services Act.** Business → declare **not a trader**. That
   fits while the app is free with no purchase. If the unlock is sold later,
   switch to trader, which means a public address, phone and email on the
   EU product page, or leave EU storefronts out.
6. **Availability.** Pricing and Availability → confirm the countries
   (all, by default). If you declared "not distributing in the EU", untick
   the EU.
7. **Agreements.** Only the **Free Apps** agreement is needed for 1.0. The
   API was blocked until an agreement was accepted on Nov 24; if it fails
   again with "A required agreement is missing or has expired", check
   developer.apple.com/account and App Store Connect → Business.
8. **Submit for review.** Submit the iOS and macOS versions. Both are set to
   release automatically after approval (`AFTER_APPROVAL`); change that on the
   version page for a manual release.
9. **After approval.** Update the Lantern project on mjgibson.com: drop
   "Coming soon to the App Store" in `src/content/placeholders.tsx` (the
   `cadence` entry) and `src/data/projects.ts` (`cardBlurb`), and add the App
   Store link. Then delete this file.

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
