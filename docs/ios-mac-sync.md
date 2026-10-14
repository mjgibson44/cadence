# iOS + Mac sync — activation and remaining work

> **2026-10-13 (evening): sessions the Mac logged never reached the phone.**
>
> - A conflict (`serverRecordChanged`) hands back the server's record
>   **without its asset** — CloudKit doesn't download assets for it — so
>   `handleSent` always took its "no blob" branch, which forgot the record's
>   version tag. Every retry was then a fresh insert that collided again, and
>   a fetch that had already brought the newer version had its tag wiped
>   too, leaving nothing new to fetch. The device's sessions stayed off the
>   server. Now a conflict fetches the record whole
>   (`CloudKitTransport.fetchWhole`), merges, and resends on its tag.
> - Merging another device's sessions now says when this device holds
>   something that copy lacks (`StatsStore.merge` → true), and sync sends the
>   union back. Compared by stamp with a millisecond's slack: stamps make the
>   trip as seconds since 1970 and come back a hair off.
> - A `push()` asked for while applying another device's change — the
>   session logged by `letGoOfDay` — was dropped; it now goes once the apply
>   finishes.
> - The session payload encodes with sorted keys, so an unchanged log is
>   no longer re-uploaded on every push.

> **2026-10-13 (later): one device runs the day, and the phone can be it.**
>
> - The phone can now plan and run the day too — morning sheet, ideal day,
>   autopilot, sit/stand — behind **Settings → Day → Run my day on this
>   iPhone** (`PreferencesStore.runsDayHere`; always on for the Mac, off by
>   default on the phone, so an update changes nothing for a phone that was
>   only looking). Off, the phone behaves exactly as before.
> - **One device holds the day at a time.** `LiveDay` now carries the holder
>   (`controllerId` = `DeviceIdentity.id`, a per-install UUID never synced),
>   `claimedAt`, the sit/stand clock, and the plan's pins/skips/pause. A device
>   claims the day by starting it, starting a session, resuming it, or **Take
>   over** (both devices, in the foot's `ElsewhereRow`). The newest claim wins;
>   only the holder plans, prompts, holds a session and publishes.
> - **Handing over without double-logging.** Take over adopts the running
>   session as-is (same start and end) and publishes its start as
>   `adoptedStart`. The device letting go (`AppState.letGoOfDay`) drops that
>   session unlogged; anything else it was running is logged up to the claim.
>   `SyncService.adoptLive` makes sure a retry after a CloudKit conflict
>   sends the record that took the day, not the stale one; an older claim
>   landing on top of a newer one is republished over (`republishLive`).
> - This replaces the 2026-10-02 "each device runs its own session" rule for
>   devices that run the day; a phone with the switch off still runs its own
>   sessions independently, as before. Records from older builds have no
>   claim and are beaten by any claim.
> - **The phone while it's put away.** iOS suspends the app, so every prompt
>   is scheduled ahead as a Time Sensitive notification (`Reminders.make`, a
>   pure walk of the plan through `Autopilot.decide`; `NotificationService.
>   schedule`) and recomputed on every change. Buttons on them act in the
>   background. A reminder due within two minutes is left to fire unless the
>   change was the user's own. Needs the
>   `com.apple.developer.usernotifications.time-sensitive` entitlement;
>   `tools/ensure-profiles.py` switches the capability on before making the
>   App Store profile.
> - **Live Activity** for the running session (Lock Screen, Dynamic Island,
>   and full screen in StandBy via `isActivityFullscreen`) —
>   `SessionActivityAttributes`, `SessionActivityService`,
>   `CadenceWidgets/SessionLiveActivity.swift`. Its buttons are
>   `LiveActivityIntent`s that run in the app process. Kept alive between
>   sessions on a day run from the phone, because a backgrounded app can
>   update an activity but not start one.
> - Handover details settled after review: the session taken over is kept
>   on the persisted `DayClaim` (survives a relaunch); a claim is always
>   stamped after the one it beats (clock skew can't lose a Take over);
>   turning the phone's switch off publishes a `released` claim, so a Mac
>   that missed the takeover still lets go of the session; a restored
>   session the other device took is not logged; and `recordSession` skips
>   an entry already logged with the same type and start.
> - Known limits: no presence detection on the phone (no "away" questions,
>   no idle reminder, prompts always fire); a phone that lost the day while
>   suspended can still deliver a reminder it had scheduled until a push
>   wakes it; the phone only sees calendars added to iOS Calendar; two Macs
>   now hand the day between them too; a device restored from another's
>   backup shares its `DeviceIdentity.id` until reinstalled.

> **2026-10-13: push-driven sync, and the Mac's day on the phone.**
>
> - `CloudKitTransport` now runs on `CKSyncEngine`, in a custom zone
>   (`CadenceSync`) rather than the default one. The zone carries a database
>   subscription, so a change on one device sends a silent push and the
>   others fetch within seconds — background push, item 3 below, is done.
>   The engine creates the zone before writing (pitfall 2 no longer applies),
>   fetches only what changed, and retries offline/throttled/signed-out
>   failures itself. Records are still `SyncBlob` with a `blob` asset, so
>   **no schema change** — nothing new to deploy to Production.
> - Needs the push entitlement (`aps-environment`, `$(APS_ENVIRONMENT)`:
>   development, production under Distribution) and, on iOS, the
>   `remote-notification` background mode (`CadenceiOS-Info.plist`). The
>   existing profiles already carried push. `PushRelay` in `CadenceApp.swift`
>   registers and fetches on a push; a 60s (phone) / 5 min (Mac) poll is the
>   backstop.
> - Engine state, each record's system fields and a digest of what the server
>   holds persist under `cadence.cloudSync.*` in UserDefaults. A save that
>   loses a race (`serverRecordChanged`) merges the server's copy and resends
>   the union, built at send time from the stores (`payloadProvider`).
> - The key-value fallback now only counts failures the engine won't retry.
>   Being offline used to count, so a Mac waking from sleep fell to KVS for
>   days (Macs are rarely relaunched) while the phone read CloudKit — both
>   reported success, neither saw the other.
> - Moving off the default zone: each launch reads the old default-zone
>   records once and merges any written in the last 30 days, so a device
>   still on an older build keeps meeting the new ones. Past 30 days they're
>   ignored — tombstones compact at 90, and an abandoned blob would resurrect
>   deletions. Safe to delete `readLegacyZoneOnce` once every device updates.
> - **The live day** (`cadence.sync.live`, `LiveDay`): the Mac publishes
>   today's plan and its running session whenever either changes; the phone
>   shows the plan on the Day page (and plans its suggestions from it) and
>   the Mac's session as "on your Mac" in the foot and the day list. Read
>   only and replaced, never merged or adopted — the 2026-10-02 decision
>   below stands. A session over two hours past its end, or yesterday's
>   record, shows nothing.

> **2026-10-02: the running session no longer syncs.** Each device runs its
> own session and sit/stand clock; the `liveSession` and `posture` keys are
> gone from what's tracked, and anything an older build still writes there is
> ignored. Keeping two live timers agreeing proved unreliable in use (the phone
> showing Focus while the Mac ran Eat), and wasn't worth much. Everything a
> session leaves behind — the log entry, its write-up — still syncs, as do
> habits, sleep, session types, day records and the ideal day.

Notes on cross-device Cadence: how sync works, the traps in it, and what's
left. Sync is **live** as of 2026-08-24.

Last updated: 2026-08-25. Sync landed in PR #7; activated afterwards.

> **If you're here for "Cannot create new type SyncBlob in production
> schema" (CKError 12):** the CloudKit schema was never deployed to the
> Production environment, which TestFlight builds use. See
> [Development and Production are separate databases](#development-and-production-are-separate-databases).
> It's a one-time console step; no code change can fix it.

---

## Where things stand

| Piece | State |
|---|---|
| Active session survives quit/relaunch | **Live** |
| iOS target (`CadenceiOS`) | **Builds signed**; runs in Simulator |
| History sync (habits, sleep, sessions) | **Live** — CloudKit, KVS fallback |
| Live active-session sync | **Live** — CloudKit, KVS fallback |
| CloudKit production schema | **Not deployed** — TestFlight builds fall back to KVS until it is |

Apple Developer Program enrolment completed 2026-08-24 and sync was activated
the same day. Team ID **`YP8F3MJ2Y3`** (individual enrolment converted the
existing personal team, keeping its ID).

### Bundle identifier changed — read this before touching defaults

The original `com.cadence.app` is **registered to another developer**; App IDs
are globally unique, so it could never be claimed. `com.mjgibson.cadence` was
also taken. The app is now **`com.mjgibson44.cadence`** (both targets, so they
share one iCloud key-value store).

`UserDefaults` is keyed by bundle ID, so that rename orphaned the settings that
live *only* there — custom session types, blocked websites, calendar selection
and the Summary preferences. `Cadence/Services/LegacyDefaults.swift` copies
`cadence.*` keys across from the old domain on first launch and then no-ops.
**Don't delete it** until you're certain no machine still holds data under
`com.cadence.app`. Habits, sleep and stats were never at risk — they also write
to `~/Library/Application Support/Cadence/*.json`, which is path-keyed.

### Entitlements

Key-value storage only:

```xml
<key>com.apple.developer.ubiquity-kvstore-identifier</key>
<string>$(TeamIdentifierPrefix)$(CFBundleIdentifier)</string>
```

An earlier draft also declared a CloudKit container (`iCloud.com.cadence.app`),
which caused *"An iCloud Container with Identifier ... is not available"* in
Xcode. KVS doesn't need a container — its identifier is already unique via the
team prefix. **Don't re-add CloudKit entitlements** unless the transport is
actually swapped to CloudKit.

### Account cleanup outstanding

Diagnosing the App ID collisions registered a throwaway identifier,
`com.mjgibson.cadence1787608305x9q`. Delete it at developer.apple.com →
Certificates, Identifiers & Profiles → Identifiers. Harmless clutter.

---

## How the sync works (so you don't have to re-derive it)

`Cadence/Services/SyncService.swift` sits behind a `SyncTransport` protocol.
Sync launched on **iCloud key-value storage** (tiny data, no schema, pushes in
seconds) and later moved to **CloudKit** as the default because the session log
grows without bound toward the KVS 1MB cap. KVS remains the automatic in-launch
fallback when CloudKit errors repeatedly. The protocol boundary keeps the merge
logic identical across both.

Keys: `cadence.sync.habits`, `.sleep`, `.sessions`, `.sessionTypes`,
`.liveSession`.

The stores do the hard part. Every record carries a `modified` timestamp and
supports tombstones (`Cadence/Models/Mergeable.swift`), so the sync flow is just
"merge whatever the other device has, then re-upload the union" — which
converges regardless of write order.

### Two invariants worth protecting

**1. Only the device that changes a session records it to the log.**
A device adopting a remote change clears or replaces its session *silently*
(`AppState.adoptRemoteSession`). If both devices logged the same work it would
appear twice under two different UUIDs, and the union-merge can't tell those
are duplicates. Test: `testAdoptingAnEndDoesNotDoubleLogTheSession`.

**2. Stock defaults are backdated.** `SessionTypeStore` seeds its defaults
(and migrates the legacy v1 array) with `modified: .distantPast`-ish stamps, so
a fresh install's untouched copy of `focus` never overwrites the customised
copy on your other device. Test: `testFreshInstallAdoptsAnotherDevicesCustomisations`.

**3. Unticking must beat a stale tick.**
Habit completions are stored per `(date, habitID)` with timestamps, not as a
set of "completed" IDs — otherwise a stale device re-adds something you
unticked. Test: `testUntickPropagatesRatherThanBeingResurrected`.

### Tests share the app's UserDefaults domain

`TEST_HOST` is Cadence.app, so `UserDefaults.standard` inside tests **is** the
real app's domain. Every store therefore takes `persisted: false`, including
`SessionTypeStore` — a test that constructs a persisting store will overwrite
your actual data. Prefer injecting in-memory stores into `AppState`.

### CloudKit pitfalls, all hit for real

Six defects, in the order they bit. Each looked like "sync doesn't work":

1. **`CKQuery` on an auto-created schema** → CKError 15. Auto-created record
   types have no queryable index. Fetch by `CKRecord.ID` instead; the record
   names *are* the sync keys.
2. **Custom zone** → `serverRejectedRequest` wrapping `CKInternalErrorDomain
   2000` on the second device. A custom zone must exist server-side before it
   can be read. The default zone always does. Cost: no zone subscription, so
   no background push — sync runs on launch, foreground and after edits.
3. **`modifyRecords` result counting.** It returns one result per *attempted*
   record, failures included, and `try? result.get()` discards the reason. So
   four failed saves read as "uploaded 4 record(s)" for several rounds, while
   the CloudKit Console showed no `SyncBlob` record type at all. Always inspect
   per-record results.
4. **Fetching before `trackedKeys` was set.** `CloudKitTransport` fetched once
   from its initializer, before `attach()`, so it fetched nothing — and nothing
   triggered another, because `sync()` only read the transport's cache. CloudKit
   was upload-only. Hence `SyncTransport.refresh()`.
5. **Uploading after a failed read.** A device that can't read is working from a
   stale copy; publishing it overwrites the other device's newer data. That's
   how 54 deleted habits came back on the phone. Failed read ⇒ don't push.
6. **Production has no just-in-time schema** → CKError 12
   (`invalidArguments`), *"Cannot create new type SyncBlob in production
   schema"*, on every upload from a TestFlight build (surfaced 2026-08-25,
   right after the first TestFlight install). Saving a record of an unknown
   type auto-creates the type only in the **Development** environment, which
   is where every Xcode-run build had been writing. TestFlight and App Store
   builds use **Production**, which never auto-creates. The schema must be
   deployed by hand — see the next section. No client code can create a
   production record type, by design.

The through-line: `FakeTransport` models the *interface* faithfully and none of
the real behaviour — a cache needing refills, per-record failures, schema
requirements. Tests against it cannot prove CloudKit works; only a second real
device can.

### Development and Production are separate databases

Which CloudKit environment a build talks to is decided by how the build is
signed, not by anything in the code:

| Build | Environment |
|---|---|
| Run from Xcode (debug) | Development |
| TestFlight | Production |
| App Store | Production |

Two consequences:

1. **The schema must be deployed to Production once** (and again after any
   future schema change): [icloud.developer.apple.com](https://icloud.developer.apple.com)
   → container `iCloud.com.mjgibson44.cadence` → make sure the environment
   selector says **Development** → Schema → **Deploy Schema Changes…** →
   confirm `SyncBlob` (with its `blob` asset field) is in the changeset →
   Deploy. Until then, production builds fail every upload with pitfall 6.
   `xcrun cktool` can export/import the development schema but cannot promote
   it to Production; only the console can. Deploying is additive and safe —
   record *types* deploy, records don't, and existing data is untouched.
2. **A debug build and a TestFlight build silently don't sync via CloudKit,
   even after the schema is deployed and neither shows an error** — they
   read and write different databases. To verify cross-device CloudKit, put
   both devices on the same build type (e.g. both TestFlight). A debug build
   can also be pointed at Production via the
   `com.apple.developer.icloud-container-environment` entitlement, but that
   key is only valid in development-signed builds — don't leave it in the
   entitlements files `testflight.sh` archives with.

Key-value storage has no environment split — one store per user per app —
which is why KVS sync worked across mixed build types without this ever
mattering before.

### Don't query CloudKit for these records

The first CloudKit build fetched with a `CKQuery`, which failed on the second
device with **CKError 15 (`serverRejectedRequest`)**: an auto-created schema
has no queryable index, so querying it is rejected outright. The record names
*are* the sync keys, so `CloudKitTransport.fetchAll` fetches them by
`CKRecord.ID` — no schema dependency, and records that don't exist yet come
back as per-id failures instead of throwing. `SyncTransport.trackedKeys`
carries that key list.

### Crash to avoid re-introducing

`NSUbiquitousKeyValueStore.default` raises an **Objective-C exception**
(uncatchable from Swift) when the app lacks the KVS entitlement or the user
isn't signed into iCloud. `CloudKeyValueTransport.isAvailable` gates
construction; `SyncService.makeDefault()` returns the inert transport otherwise.
Don't remove that guard.

---

## Testing

`CadenceTests/SyncServiceTests.swift` has 22 tests across four classes, run
against `FakeTransport` (in-memory, no account or network):

- `SyncServiceTests` — 8 tests: habit created on one device arriving on the
  other, tick propagation, the untick/tombstone case, sleep entries, sessions
  unioning rather than overwriting, repeated sync converging, local edit
  surviving its own iCloud echo.
- `LocalEditPublishingTests` — 3 tests: edits actually reaching the transport.
- `SessionTypeSyncTests` — 5 tests: renames and new types propagating,
  deletions staying deleted, a fresh install adopting customisations, and the
  legacy v1 array migrating.
- `LiveSessionSyncTests` — 6 tests: session start propagating with identical
  end time, ending on one device clearing the other, no double-logging,
  extending moving the other's end time, stale record not rolling back a newer
  local edit, type switching.

Whole suite: `xcodebuild -project Cadence.xcodeproj -scheme Cadence \
  -configuration Debug -destination 'platform=macOS' test` (134 tests).

iOS: `xcodebuild -project Cadence.xcodeproj -target CadenceiOS \
  -sdk iphonesimulator -configuration Debug build`.

---

## Remaining work

Two-device sync was **verified working** on 2026-08-24 (Mac ↔ iPhone 17).
Doing so surfaced one bug worth remembering: local edits were never published.
`push()` only ran on launch and on ending a session, so a habit tick or sleep
edit sat locally until the next cold start — while the *first* launch pushed
everything, which made it look like sync worked. The stores now announce edits
(`onChange`) and `SyncService.schedulePush` coalesces them; foregrounding also
pulls. If sync ever looks one-directional again, check those first.

1. **Assess the phone layout.** The grids are dense and
   were designed for a Mac window. Sleep in particular packs 32 columns
   (15-minute slots across two windows) and already needs a tight-gap fallback
   on narrow widths — see `SleepLayout.metrics`. Expect this to need real work,
   possibly a phone-specific layout.
2. **Tombstones dominate `habits.json`** (1,873 of them, ~160 KB) after
   cleaning up test pollution. They must outlive any offline gap or deleted
   habits resurrect, so `Merge.compacted` keeps them 90 days; the file shrinks
   to ~12 KB once they age out. Don't shorten that window casually.
3. **Consider restoring background push.** Verified working end to end on
   2026-08-24 (a Mac-side deletion propagated to the phone, 67 habits → 13).
   Because the default zone has no zone subscription, changes land when you
   next open the app rather than in the background. Options: a
   `CKDatabaseSubscription` (works on the default zone) or a periodic refresh
   while the app is open. Falling back is automatic now: after three
   consecutive CloudKit errors, `SyncService` swaps the live transport to
   key-value storage for the rest of the launch. Nothing is persisted, so
   every launch retries CloudKit — an earlier build persisted the fallback,
   which stranded the phone on KVS for good (and split the two devices across
   different stores, so they stopped syncing with each other entirely).
4. **Blocked websites and Summary preferences still don't sync.** Session
   types now do (2026-08-24). Blocked sites are Mac-only behaviour so syncing
   them is cosmetic; the Summary view toggles are arguably per-device UI state
   and were left local on purpose. Revisit if that feels wrong in use.
5. **Habit reordering is a genuine conflict.** `sortOrder` integers merge badly
   if both devices reorder. Last-write-wins per habit is what happens today;
   fractional ordering would be the fix if it becomes annoying.

## Known iOS gaps (by design)

Mac-only features are stubbed, not branched — `AppState` stays platform-free:

- **Website blocking** (`SafariBlocker`) — no Apple Events on iOS.
- **Idle nudge** (`IdleNudger`) — no system-wide idle signal.
- **Menu bar timer** — `MenuBarExtra` is macOS-only; iOS uses `WindowGroup`.

The iPhone is therefore a viewer/entry companion: grids, habits, sleep,
sessions, calendar, notifications.
