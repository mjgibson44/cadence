# iOS + Mac sync — activation and remaining work

Notes on cross-device Cadence: how sync works, the traps in it, and what's
left. Sync is **live** as of 2026-08-24.

Last updated: 2026-08-24. Sync landed in PR #7; activated afterwards.

---

## Where things stand

| Piece | State |
|---|---|
| Active session survives quit/relaunch | **Live** |
| iOS target (`CadenceiOS`) | **Builds signed**; runs in Simulator |
| History sync (habits, sleep, sessions) | **Live** — iCloud KVS |
| Live active-session sync | **Live** — iCloud KVS |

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
The real implementation is **iCloud key-value storage**, chosen over CloudKit
records because the data is tiny (~45KB), already shaped as mergeable maps, and
KVS pushes between devices within seconds with no schema or change tokens. The
protocol boundary means CloudKit could replace it without touching merge logic.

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

Five defects, in the order they bit. Each looked like "sync doesn't work":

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

The through-line: `FakeTransport` models the *interface* faithfully and none of
the real behaviour — a cache needing refills, per-record failures, schema
requirements. Tests against it cannot prove CloudKit works; only a second real
device can.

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
   while the app is open. Falling back is one line:
   `SyncService.backend = .keyValue`.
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
