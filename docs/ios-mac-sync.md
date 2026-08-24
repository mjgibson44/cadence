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

Keys: `cadence.sync.habits`, `.sleep`, `.sessions`, `.liveSession`.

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

**2. Unticking must beat a stale tick.**
Habit completions are stored per `(date, habitID)` with timestamps, not as a
set of "completed" IDs — otherwise a stale device re-adds something you
unticked. Test: `testUntickPropagatesRatherThanBeingResurrected`.

### Crash to avoid re-introducing

`NSUbiquitousKeyValueStore.default` raises an **Objective-C exception**
(uncatchable from Swift) when the app lacks the KVS entitlement or the user
isn't signed into iCloud. `CloudKeyValueTransport.isAvailable` gates
construction; `SyncService.makeDefault()` returns the inert transport otherwise.
Don't remove that guard.

---

## Testing

`CadenceTests/SyncServiceTests.swift` has 17 tests across three classes, run
against `FakeTransport` (in-memory, no account or network):

- `SyncServiceTests` — 8 tests: habit created on one device arriving on the
  other, tick propagation, the untick/tombstone case, sleep entries, sessions
  unioning rather than overwriting, repeated sync converging, local edit
  surviving its own iCloud echo.
- `LocalEditPublishingTests` — 3 tests: edits actually reaching the transport.
- `LiveSessionSyncTests` — 6 tests: session start propagating with identical
  end time, ending on one device clearing the other, no double-logging,
  extending moving the other's end time, stale record not rolling back a newer
  local edit, type switching.

Whole suite: `xcodebuild -project Cadence.xcodeproj -scheme Cadence \
  -configuration Debug -destination 'platform=macOS' test` (122 tests).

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
2. **Watch the KVS 1MB ceiling.** Habits and sleep are negligible; the session
   log grows daily (~36KB after a few months). `SyncService.isNearCapacity`
   flags at 700KB and Settings shows a warning. The fix when it matters is
   sharding the log by month or pruning old days — not a rewrite.
3. **Decide about `sessionTypeStore` and Settings.** Session types, blocked
   websites and Summary preferences are **not** synced yet; only habits, sleep,
   sessions and the live session are. Types are referenced by ID from synced
   session records, so a type existing on one device but not the other renders
   as an unknown type. Worth doing before real two-device use.
4. **Habit reordering is a genuine conflict.** `sortOrder` integers merge badly
   if both devices reorder. Last-write-wins per habit is what happens today;
   fractional ordering would be the fix if it becomes annoying.

## Known iOS gaps (by design)

Mac-only features are stubbed, not branched — `AppState` stays platform-free:

- **Website blocking** (`SafariBlocker`) — no Apple Events on iOS.
- **Idle nudge** (`IdleNudger`) — no system-wide idle signal.
- **Menu bar timer** — `MenuBarExtra` is macOS-only; iOS uses `WindowGroup`.

The iPhone is therefore a viewer/entry companion: grids, habits, sleep,
sessions, calendar, notifications.
