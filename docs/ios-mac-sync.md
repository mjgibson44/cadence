# iOS + Mac sync — activation and remaining work

Handoff notes for finishing cross-device Cadence. Everything here is **blocked
on Apple Developer Program enrolment completing** — the code is written, tested
and merged, but dormant until the iCloud entitlement can be signed.

Last updated: 2026-08-24. Merged in PR #7.

---

## Where things stand

| Piece | State |
|---|---|
| Active session survives quit/relaunch | **Live** — working today, no account needed |
| iOS target (`CadenceiOS`) | **Builds and runs in Simulator**; unsigned |
| History sync (habits, sleep, sessions) | **Code + tests done, dormant** |
| Live active-session sync | **Code + tests done, dormant** |

"Dormant" means the transport falls back to `NoSyncTransport`, so the app is
local-only and behaves exactly as it did before sync was added. Nothing breaks
while we wait.

---

## Blocked on: Apple Developer Program enrolment

Enrolment was purchased 2026-08-23 through the macOS Apple Developer app.
The subscription shows as active in System Settings, but both the Developer app
and developer.apple.com still reported "not enrolled" as of 2026-08-24.

That lag is normal (payment confirms instantly, activation is processed
separately, typically 24–48h). If it's still not active:

1. Check email from Apple, **including spam** — enrolment often stalls waiting
   on an identity-verification reply.
2. Confirm the Apple Account that bought it is the same one signed into
   developer.apple.com. Different accounts is the most common false alarm.
3. After 48h, contact https://developer.apple.com/contact — support can see
   enrolment state directly.

### Team ID

A local signing certificate exists from **free** provisioning:

```
CN = Apple Development: mjgibson44@gmail.com (2AW3WX6NA9)
OU = YP8F3MJ2Y3      ← this is the Team ID
O  = MATTHEW GIBSON  (individual account)
expires 2026-02-09
```

`YP8F3MJ2Y3` is the personal team. Individual enrolment usually converts the
personal team into the paid team and keeps the same ID, **but do not assume
it** — confirm against Developer app → Account → Membership Details first.
Signing against the wrong team fails in a confusing way. Note the certificate
above predates the subscription and expires Feb 2026; Xcode will likely want to
issue a fresh one.

---

## Activation steps, once enrolled

1. Confirm the Team ID (above).
2. Set `DEVELOPMENT_TEAM` on both targets in `project.yml`, keeping
   `CODE_SIGN_STYLE: Automatic`, then run `xcodegen`.
3. Swap the parked entitlements into place:
   ```
   cp Cadence.iCloud.entitlements Cadence.entitlements
   ```
   It declares `com.apple.developer.ubiquity-kvstore-identifier`
   (`$(TeamIdentifierPrefix)$(CFBundleIdentifier)`) plus the CloudKit container
   `iCloud.com.cadence.app`.
4. In Xcode, per target (Cadence and CadenceiOS): **Signing & Capabilities** →
   **+ Capability** → **iCloud** → tick **Key-value storage**. This registers
   the container with the account; only signed-in Xcode can do it.
5. Verify: Settings → **Sync** should read "iCloud — Synced HH:MM" instead of
   "iCloud unavailable — Signed out, local only".

Both targets intentionally share bundle ID `com.cadence.app` so they see the
same iCloud data.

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

`CadenceTests/SyncServiceTests.swift` has 14 tests across two classes, run
against `FakeTransport` (in-memory, no account or network):

- `SyncServiceTests` — 8 tests: habit created on one device arriving on the
  other, tick propagation, the untick/tombstone case, sleep entries, sessions
  unioning rather than overwriting, repeated sync converging, local edit
  surviving its own iCloud echo.
- `LiveSessionSyncTests` — 6 tests: session start propagating with identical
  end time, ending on one device clearing the other, no double-logging,
  extending moving the other's end time, stale record not rolling back a newer
  local edit, type switching.

Whole suite: `xcodebuild -project Cadence.xcodeproj -scheme Cadence \
  -configuration Debug -destination 'platform=macOS' test` (114 tests).

iOS: `xcodebuild -project Cadence.xcodeproj -target CadenceiOS \
  -sdk iphonesimulator -configuration Debug build`.

---

## Remaining work after activation

1. **Verify sync on two real devices.** The fake-transport tests prove the
   orchestration; they can't prove iCloud propagation, latency, or what happens
   when a device is offline for a day. This is the main open risk.
2. **Sideload to the iPhone and assess the layout.** The grids are dense and
   were designed for a Mac window. Sleep in particular packs 32 columns
   (15-minute slots across two windows) and already needs a tight-gap fallback
   on narrow widths — see `SleepLayout.metrics`. Expect this to need real work,
   possibly a phone-specific layout.
3. **Watch the KVS 1MB ceiling.** Habits and sleep are negligible; the session
   log grows daily (~36KB after a few months). `SyncService.isNearCapacity`
   flags at 700KB and Settings shows a warning. The fix when it matters is
   sharding the log by month or pruning old days — not a rewrite.
4. **Decide about `sessionTypeStore` and Settings.** Session types, blocked
   websites and Summary preferences are **not** synced yet; only habits, sleep,
   sessions and the live session are. Types are referenced by ID from synced
   session records, so a type existing on one device but not the other renders
   as an unknown type. Worth doing before real two-device use.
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
