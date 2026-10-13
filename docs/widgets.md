# Widgets and the menu bar popover — what shipped

Seven widget kinds covering the eight designs in
[the shortlist](widget-mockups-shortlist.html), plus the Mac menu bar popover.
The Live Activity was dropped: the update plumbing costs more than it returns,
and iOS won't let a background app start one anyway — a session begun on the
Mac could never raise one on a locked phone.

> **2026-10-13: the Live Activity is built after all**, for days run from the
> phone — see the top of [ios-mac-sync.md](ios-mac-sync.md). It needs no
> update plumbing: every clock is drawn from an instant, the activity goes
> stale at the session's end so the system redraws it counting overtime, and
> it only shows sessions the phone itself is running.

Written 2026-09-16.

> **Before the next TestFlight build: two things only the developer portal can
> do.** See [What the portal still needs](#what-the-portal-still-needs).

---

## How a widget sees anything at all

A widget runs in its own process. It can read neither `UserDefaults.standard`
(keyed by bundle id, per container) nor
`~/Library/Application Support/Cadence/*.json` (inside the app's sandbox). So
there is one app group, and two files in it:

| File | Written by | Read by |
|---|---|---|
| `widget-snapshot.json` | the app, only | both |
| `commands/<uuid>.json` | the extension, only | both; the app deletes |

Single writer per file, which is why neither needs file coordination.

### The snapshot

`Cadence/Shared/WidgetSnapshot.swift` — a derived read model, a couple of KB,
rebuilt from the stores on every publish. Deliberately *not* the stores
themselves: moving `StatsStore` and friends into the group container would
touch every store, need a rename-class migration of exactly the kind
`LegacyDefaults` exists to clean up after, and hand a second process write
access to data that syncs. This derives, so it can never be the reason data is
lost — delete it and the next launch rebuilds it.

**The one invariant worth protecting: instants, never countdowns.**
`ActiveBrief` carries `targetEndDate`, not `remaining`. Widgets render clocks
with `Text(_:style:.timer)` and progress with `ProgressView`, so they tick on
their own. WidgetKit allows a widget a few dozen timeline refreshes a day —
nowhere near enough to count seconds — and this is what makes that not matter.
"+5m" costs one publish rather than one every second afterwards.
`SyncService.pushPosture` already follows the same rule. There is a test named
after it.

`WidgetBridge.snapshot(...)` is a pure function of the stores, so the whole
derivation is testable without touching a container. `AppState` publishes:

- from `persistActiveSession()` — every start, end, extend, switch and remote
  adoption comes through there
- from every store's `onChange`. `SyncService.attach` already claims that
  single slot on all four stores, so rather than widen the hook into a list,
  `observeStoresForWidgets()` wraps the existing closure
- from `onAppear`, **every launch and not only on change** — a widget added
  before the app has ever published has nothing to read, and its habit picker
  would be empty

### Ticking a habit from the widget

An `AppIntent` fired from a widget runs in the **extension's** process, which
can't reach `HabitStore`. So `ToggleHabitIntent` writes a command, and:

- the widget lays outstanding commands over the snapshot when it draws
  (`WidgetSnapshot.applying(_:)`), so the tick appears immediately
- the app drains them on launch, on foreground, and on a Darwin notification
  the extension posts — and *then* the tick becomes the truth underneath

Ticking today also moves the streak in the overlay, in both directions,
because the grace day means an unticked today is reporting the run that ended
yesterday.

**Sessions deliberately don't work this way.** "Only the device that changes a
session records it to the log" is the invariant keeping the union merge from
double-counting, and a second *process* is the same hazard as a second device.
Habit completions are already stored per `(date, habitID)` with timestamps,
precisely so a stale writer can't resurrect something unticked — which is
exactly what an out-of-process writer needs.

### The grace day, which everything about habits rests on

`HabitStore.streak(for:asOf:)` counts from **yesterday** when today isn't
ticked, on the grounds that today isn't over. `streak(for:endingOn:)` has no
grace, because a past day is finished. The snapshot uses the first.

At 2pm a night-time habit like "Brush teeth" is necessarily unticked. A widget
that read that as a broken 128-day run would be wrong every morning of its
life. Tested as
`testAnUntickedTodayKeepsYesterdaysRunRatherThanBreakingIt`.

---

## The widgets

| Kind | Design | Families |
|---|---|---|
| `Today` | H7 — habits and the running session | medium |
| `HabitsToday` | H1 — today's habits, tickable | small, medium |
| `HabitWeek` | B2 / H6 — each habit's week | small, medium |
| `HabitTrail` | H8 — each habit's last 14 / 28 days, rolling, with its streak | small, medium |
| `Week` | B1 / C1 — seven day ribbons | small, medium |
| `WeekCard` | D1 — the Week page | large |
| `TodayColumn` | A1 — the Day page's hour column | small |
| `DayRibbon` | A4 — the day on one track | small |

Four of them carry `SelectHabitsIntent`, so the user can pick which habits
show. Unconfigured, they take the first five (six for `HabitTrail`) from
`enabledHabits`, which is already sorted by `sortOrder` — the order the habits
are listed in Settings.

**Five is the cap, measured rather than guessed:** rows are 15pt on a 7pt
rhythm and a small widget's header leaves 119. A sixth overflows by 3. The
medium families have the same height and only more width, so what that width
buys is the habit's full name and its streak chip, not more habits.

### Where the drawing lives

- `DayPainter` — "what was happening at this minute?", asked once so the
  ribbon, the block row and the hour column can't slowly disagree
- `DayRibbon` — continuous proportional segments, floored at 1.5pt. The app's
  288 five-minute blocks would be about a point each on a medium widget
- `DayBlocks` — the app's real grid at quarter-hour resolution, for the large
  card, which is the only size with room for 96 of them
- `HourColumn` — 24 rows sized from the space available. An hour label is
  taller than the row it names, so only every sixth is drawn and it overflows
  into blank neighbours

### Why the palette moved

`Theme.swift` reaches `DaySummaryLayout`, which reaches most of the app, so a
widget target that listed it would compile half of `Cadence/`. The tokens —
colours, radius, `NamedColor`, the icon set and `TypeIcon` — are now in
`Cadence/Shared/Palette.swift`, declared once and extended by `Theme.swift`
with the pickers and the shared controls. One declaration, so the palette
can't drift into two.

---

## Looking at them without a phone

`CadenceTests/WidgetRenderTests.swift` renders every family at its real point
size to `$TMPDIR/cadence-widgets/*.png`, and the menu bar popover renders both
ways round from `SnapshotRenderTests`. The path is printed as `WIDGET-DIR` in
the test log.

The widget views are compiled into the test target as well as the extension —
hence the `#if WIDGET_RENDER_TESTS` import at the top of each. Without that,
the only way to look at a widget is to build it, install it, and add it to a
home screen by hand.

---

## The Mac menu bar

`MenuBarExtra` is now `.menuBarExtraStyle(.window)`, so clicking it gets a real
view instead of one line of disabled text. Almost nothing new was written:
`SessionProgressBar` is already standalone, and
`sessionControlChips(state:config:)` is a free function rather than a view
precisely so its chips stay separate subviews and drop into a layout like this
unchanged.

Costs of `.window`: ⌘O and ⌘Q stop being free, so they are explicit rows; and
there is no right-click menu, which would mean hand-rolling an `NSStatusItem`
to get back.

The Mac deliberately has **no app group**. The popover runs in-process and
shares nothing, so adding the entitlement would mean regenerating the Mac App
Store profile for no gain. `SharedContainer.directory` is nil there and every
writer treats that as "nothing to publish" rather than as an error. Whenever
macOS widgets are wanted, that is the line to change.

### A bug fixed on the way past

`updateMenuBarTitle` formatted with `TimeFormatting.mmss`, which has no hours,
while the app's own `sessionClockText` rolls over past one. A two-hour session
— a stock entry in `Constants.Duration.sessionPresets` — read `120:00` in the
menu bar and `1:59:47` everywhere else. Both now go through
`TimeFormatting.sessionClock`.

---

## Signing

**Xcode's automatic signing handled the app group itself.** Building for a
device with `-allowProvisioningUpdates` registered
`com.mjgibson44.cadence.widgets`, created the group, enabled App Groups on both
App IDs and issued development profiles carrying it — verified by reading the
entitlements back out of the signed `.app` and `.appex`:

```
com.apple.security.application-groups => [ group.com.mjgibson44.cadence ]
```

So the capability is on the App IDs now, which is what the **distribution**
profiles need in order to inherit it. That part is not yet proven: the App
Store Connect API exposes bundle ids and profiles but not app groups, so
`ensure-profiles.py` cannot *set* the capability — it reads it and warns if it
has gone missing. If a TestFlight build ever fails with a provisioning
mismatch, that warning is the thing to read; the fix is
developer.apple.com → Identifiers → the App ID → App Groups.

Everything else is automatic: `ensure-profiles.py` registers the widgets'
bundle id and mints **Cadence Widgets App Store** alongside the existing
profiles, and `verify-entitlements.py` checks the group survived into the
signed `.appex` — the same class of check that caught build 29 shipping
without iCloud.

The **iOS** entitlements changed, so its App Store profile needs regenerating
(the script does that). The **macOS** ones did not, on purpose.

---

## Known gaps

- **No deep links.** Tapping a widget opens Cadence at whatever screen it was
  on. Routing to a specific day or the New Session sheet needs a URL scheme,
  and the iOS target builds its Info.plist from `INFOPLIST_KEY_*` settings,
  which have no entry for `CFBundleURLTypes`. Adding one means giving that
  target a real Info.plist — worth doing, but it is its own change.
- **Nothing starts a session from a widget.** That is the half of
  interactivity the command queue was avoided for; it needs the queue extended
  to sessions and the invariant thought through properly.
- **The widgets have not been seen on a real home screen.** They render
  correctly at real point sizes from the test harness, the extension builds and
  signs, and the snapshot has been verified landing in the group container in
  the Simulator — but the last mile is a device.
