# Widgets, Live Activities and the Mac menu bar — exploration

Three asks, one piece of shared plumbing underneath them:

1. An **iOS home screen widget** — daily and weekly views, at several sizes.
2. A **Live Activity** for the running session (Lock Screen + Dynamic Island).
3. **Clicking the Mac menu bar** showing the session that's running.

Nothing here is built yet. This is the design space, the plumbing all three
need, and the traps worth knowing before any of it is written.

**Mockups: [`docs/widget-mockups.html`](widget-mockups.html)** — every option below drawn at
real point sizes with the app's own palette and icon set. Open it in a browser.

**Shortlist: [`docs/widget-mockups-shortlist.html`](widget-mockups-shortlist.html)** — the eight
picked out of that, with the trims applied. The Live Activity (Part 2) is **dropped**: the update
plumbing costs more than it returns.

**Built: [`docs/widgets.md`](widgets.md)** — what actually shipped, and the two
developer-portal steps that have to happen before the next TestFlight build.
This file is the exploration it came out of; read that one for the code.

Written 2026-09-16 against `funafuti`.

---

## The one thing that gates all three: a shared read model

A widget extension and a Live Activity's UI both run in **separate processes**
from the app. Neither can see `UserDefaults.standard` (keyed by bundle id, per
process container) nor `~/Library/Application Support/Cadence/allDailyStats.json`
(inside the app's own sandbox container). Today every store reads exactly those
two places, so today a widget would render an empty day.

### App Group

Add `com.apple.security.application-groups` to both app targets and to the new
extension targets.

```xml
<key>com.apple.security.application-groups</key>
<array>
    <string>group.com.mjgibson44.cadence</string>
</array>
```

**Trap: macOS wants the Team ID prefix.** On iOS the identifier is
`group.com.mjgibson44.cadence`; a sandboxed macOS app needs
`YP8F3MJ2Y3.group.com.mjgibson44.cadence`. Same group, two spellings —
resolve it once behind a constant, not at each call site:

```swift
enum SharedContainer {
    #if os(macOS)
    static let appGroup = "YP8F3MJ2Y3.group.com.mjgibson44.cadence"
    #else
    static let appGroup = "group.com.mjgibson44.cadence"
    #endif
}
```

**Trap: this is the second identifier rename.** `LegacyDefaults` exists because
`com.cadence.app` → `com.mjgibson44.cadence` orphaned everything living only in
`UserDefaults`. Moving the stores' persistence into the group container would
be the same class of change, with the same class of data loss. So — don't.

### Publish a snapshot, don't move the stores

Two ways to feed the widget:

| | Move store persistence into the group container | Publish a purpose-built snapshot |
|---|---|---|
| Blast radius | `StatsStore`, `HabitStore`, `SleepStore`, `SessionTypeStore`, `LegacyDefaults`, every file URL | One new file, a handful of call sites |
| Migration | Another rename-class migration for every store | None — the snapshot is derived, disposable, rebuildable |
| Widget cost | Decodes the whole history (habits.json alone was ~160 KB with tombstones) | Decodes a few KB |
| Sync risk | The extension can now write data sync must merge | Extension reads only |

**Recommendation: the snapshot.** The stores keep their current homes; a small
`WidgetBridge` writes a derived read-only file into the group container whenever
anything the widgets show changes.

```swift
/// Everything the widgets and the menu bar popover render, and nothing else.
/// Derived, disposable, rebuilt from the stores on every publish — so it never
/// needs a migration and can never be the reason data is lost.
struct WidgetSnapshot: Codable {
    var generatedAt: Date
    var types: [TypeBrief]          // id, name, SF symbol, colour hex, mode, dailyGoalMinutes
    var days: [DayBrief]            // the last 14, oldest first
    var active: ActiveBrief?        // typeId, startDate, targetEndDate, totalDuration
    var posture: PostureBrief?      // phase, when it next switches
    var suggestion: SuggestionBrief?// typeId, minutes, reason
    var habits: [HabitBrief]        // id, name, icon, colour, kept-per-day, streak, longest
    var nextEvent: EventBrief?      // title, startDate
}

struct DayBrief: Codable {
    var key: String                 // yyyy-MM-dd
    var spans: [Span]               // typeId + start/end, notes and food excluded
    var minutesByType: [String: Int]
    var sleepMinutes: Int?
}
```

**The invariant that makes the clocks work: store instants, never countdowns.**
`ActiveBrief` carries `targetEndDate`, not `remaining`. The widget and the Live
Activity then render with `Text(timerInterval:)` and
`ProgressView(timerInterval:countsDown:)`, which tick on their own without a
single timeline entry or activity update. This is the same rule
`SyncService.pushPosture` already follows ("an anchor instant plus banked
totals — never a countdown"), for the same reason.

### Sharing the drawing code

The widget target should compile the pure pieces directly rather than gaining a
framework: `Models/`, `Utilities/DayRows.swift` (which carries `DayTimeline`),
`Utilities/PeriodRows.swift`, `Theme.swift`, `TimeFormatting.swift`. All are
Foundation/SwiftUI-only. XcodeGen takes a per-file `sources` list, so this costs
a dozen lines in `project.yml` and no packaging complexity. The price is
duplicate compilation, which at this size is nothing.

### When to publish

`StatsStore.onChange` is already claimed by `SyncService`. Rather than fight
over the single slot, either widen it to a list of observers or have `AppState`
call `WidgetBridge.publish()` at the points it already funnels through:

- `persistActiveSession()` — start, end, extend, switch, remote adoption
- the stores' change hooks — a logged session, a reflection, a habit tick, sleep
- `onAppear` and the foreground notification
- after `SyncService` merges a remote payload

Then `WidgetCenter.shared.reloadAllTimelines()`. Debounce it the way
`schedulePush` already coalesces — a reflection sheet can fire several edits in
a second.

---

## Part 1 — iOS home screen widgets

### The house style, and where it fights the platform

Cadence's identity is a **dark ledger**: `#141414`, a 2pt radius on everything,
five-minute blocks in muted type colours, figures right-aligned in columns. A
widget should read as a piece torn off the app, not a generic summary card.
Three collisions to decide up front:

**Light mode.** Widgets follow the system appearance; the app is hard-wired
`.preferredColorScheme(.dark)`. Ship the card fixed-dark for v1 — legitimate,
common, and keeps the palette exactly as designed. An adaptive light variant
means re-checking twelve type colours on a light ground, which is real work for
a mode the app itself doesn't have.

**Lock Screen / StandBy strip the colour.** Accessory families render in a
monochrome vibrant mode, so a grid whose meaning *is* colour becomes a grey
smear. Those families need a different encoding — density as shading, or one
type at a time.

**Five-minute blocks don't survive the small sizes.** 288 blocks across a
medium widget's ~305pt of content is ~1pt each. Suggested rule:

| Size | Day drawn as |
|---|---|
| small, medium | **continuous proportional segments** — each session a rect scaled to the width, floored at ~1.5pt so a 10-minute break still shows as a tick |
| large, extraLarge | the app's **quantised blocks**, at 15-minute grain (96/day) |

That deliberately diverges from the app's grid at the small end. The
alternative — quantising to the hour so the blocks stay visible — makes a
25-minute focus session shade a whole hour, which is a lie the ledger shouldn't
tell.

### Small (2×2) — daily

**A1 · Today's column.** The Day page's hour column, vertical, coarse grain,
hours numbered every six, with the now-line. Under it: the running session's
name and countdown, or the suggestion chip when idle. *The most recognisably
Cadence of the small options.*

**A2 · Goal bars.** Four stacked bars in type colours — Focus, Break, Move,
Needs — each filled `minutes(for:) / dailyGoalMinutes`, with the day's focus
total as the headline figure. Worth calling out: **`dailyGoalMinutes` currently
has no UI anywhere.** It's configured in settings and consumed only by
`suggestedNextSession()`. This widget would be the first place the user can see
a goal they set. That makes it the highest-value small option even though A1 is
the prettier one.

**A3 · What's next.** `suggestedNextSession()` as the whole widget: the type
chip in its colour, the minutes, and the reason it already produces — "47m left
to hit today's focus goal", "It's been 47 min since your last break". Flips to
countdown + progress bar while a session runs. Pairs with an interactive Start
button (see below) to become the fastest way to start a session on the phone.

**A4 · Day ribbon.** One horizontal 24h ribbon, a big total beneath. The
cheapest to build and the least it could say.

### Small (2×2) — weekly

**B1 · Seven ribbons.** The Week card's day rows, miniaturised: seven rows,
weekday letter on the left, each row a full-day ribbon. Literally the Week page
cropped — the most on-brand weekly option, and it reads as texture even when
individual sessions don't resolve.

**B2 · Habit week.** The habit grid, 7 columns × N habits, streak chips on the
right. Reuses `PeriodHabitStat` untouched. Degrades badly past ~4 habits.

### Medium (4×2)

**C1 · Week ribbons + totals.** B1 at full width, plus a right-hand column with
the week's top three type totals from `PeriodSummary.typeStats`. *Strongest
medium candidate* — it's the Week page's two best sections side by side.

**C2 · Today in detail.** Left: the vertical day column. Right: the last three
or four entries as the Day list draws them (icon, name, `compactRange`), with
the active session pinned at the bottom. Most useful mid-day.

**C3 · Goals + next.** The four goal bars across the top, the suggestion chip
with a Start button beneath. The "act on it" widget rather than the "read it"
one.

**C4 · Week heat table.** Rows = session types, columns = the seven days, each
cell the type's colour at an opacity scaled to minutes. Reads as a proper
ledger, and — because it encodes with density rather than hue — it's the one
design that survives the Lock Screen's monochrome rendering intact.

### Large (4×4)

**D1 · The Week card.** `PeriodCard(kind: .week)` trimmed to fit: Overall
(sleep, habits), the seven day ribbons, and the session table with its Total /
Daily-avg columns. The densest, most distinctive thing this app could put on a
home screen, and the layout already exists.

**D2 · Today, whole.** The Day page: 24h column down the left at fine grain,
the day's entries listed right, goal bars along the bottom, active session bar
at the very bottom.

**D3 · Fortnight.** Fourteen day ribbons. Pattern-spotting — when you actually
take breaks, which days run long.

### Habits

Half the app is habits, and they have a visual language of their own. Three
things about the model shape every design:

**Each habit carries its own colour and icon** (`NamedColor` plus the custom
icon set), exactly as session types do. Anything that flattens them to one
accent colour throws away half of what the model knows — which is what the
first pass at B2 did, and why it's been redrawn.

**The grace day is load-bearing.** `streak(for:asOf:)` counts from *yesterday*
when today isn't ticked, on the grounds that today isn't over;
`streak(for:endingOn:)` has no grace because a past day is finished. A widget
must use the first. At 2pm a night-time habit like "Brush teeth" is necessarily
unticked — rendering that as a broken 128-day streak would be both wrong and the
single most annoying possible bug in a habit widget.

**A completion is a `Bool` per `(date, habit)`.** No count, no target. Nothing
can show "6 of 8 glasses" without a model change first.

| | |
|---|---|
| **H1 · Today's habits** (small) | `DayView`'s habit rows: icon in the habit's colour, name, tick box tinted to match, streak chip. Every box a `Toggle(isOn:intent:)`. **The widget that earns its place on a home screen.** |
| **H2 · Streak tower** (small) | `HabitStreakRow` lifted out whole — a filled block per habit carrying its streak, `cellEmpty` at zero so a lapse reads as an absence rather than a zero. |
| **H3 · Done today** (small) | `completedCount(on:)` over `enabledHabits.count` as a ring, segmented and coloured per habit, so it says *which* rather than just how many. |
| **H4 · One habit** (small) | One habit picked by configuration: the streak at full size, a fortnight run bar, one button. Needs an `AppEntity` + `EntityQuery`, since habits are user-created. |
| **H5 · The habit grid** (medium) | `HabitView`'s layout: habits across, days down, runs merged into continuous bars. Earns its keep on the *gaps* — over ten days a well-kept habit is one solid block. |
| **H6 · Week grid + streaks** (medium) | `PeriodCard`'s habit section at full width, each habit's days in its own colour. What B2 should have been. |
| **H7 · Habits + sessions** (medium) | Habits left, goals/ribbon/running session right. **The only design that doesn't make you choose which half of the app you care about today.** |
| **H8 · At risk** (medium) | Live streaks today hasn't ticked, longest run first. Only honest because of the grace day. |
| **H9 · The Habit page** (large) | `HabitView` essentially whole — pinned streak row, a fortnight of rows, every run an unbroken bar. |
| **H10 · Habit year** (large) | The year card's `habitBar`: Current and Longest per habit over one run bar. `PeriodHabitStat.longest` and `.isSuper` are already computed and used only by the year page — this is the second place they'd earn their keep. |

### iPad and Mac, nearly for free

`TARGETED_DEVICE_FAMILY` is already `"1,2"`. iPadOS adds `.systemExtraLarge`,
where **D3 scaled to a full month** is the obvious win. And if the extension is
built multiplatform, the same widgets land in macOS Notification Center and on
the macOS 14 desktop — which is a second, quieter answer to ask #3.

### Interactivity

Deployment target is iOS 17, so `Button(intent:)` and `Toggle(isOn:intent:)`
work in widgets. The tempting set: start the suggested session, tick a habit,
+5m / End on a running one.

**The trap:** an `AppIntent` fired from a widget runs in the *extension's*
process. It cannot mutate `AppState`. And it must not write to the session log
itself — sync invariant #1 is "only the device that changes a session records
it to the log", and a widget-written session the app then also logs is exactly
the double-entry that invariant exists to prevent.

The safe shape is a **command queue**: the intent appends
`{id, kind, payload, at}` to a file in the group container, optimistically
updates the snapshot so the widget redraws immediately, and posts a Darwin
notification. The app drains the queue — idempotently, by command id — on
launch, on foreground, and on that notification, and only *then* does anything
reach the stores or sync.

That's a meaningful chunk of work — **but only for sessions.** Ticking a habit
is `setCompleted(_:habitId:on:)`: one call into one store, no session log, no
invariant in the way. Habit completions already merge per `(date, habitID)` with
timestamps precisely so a stale writer can't resurrect an untick, which is the
same property an out-of-process writer needs.

**Suggested split:** v1 widgets deep-link (`widgetURL` / `Link`) and open the
app. v2 makes *habit ticking* interactive, which is the whole point of a habit
widget and needs no queue. v3 adds the command queue for session actions, where
the invariant actually bites.

### Refresh budget

WidgetKit allows a widget in regular use a few dozen timeline refreshes a day —
nowhere near enough to tick a clock. Hence the instants-not-countdowns rule:
`ProgressView(timerInterval:)` and `Text(timerInterval:)` animate with **zero**
timeline entries. What genuinely needs new entries is the day grid creeping
forward, so: entries every 30 minutes to the end of the day (≤48), plus
app-initiated `reloadAllTimelines()` on every real change. The app-driven
reloads do the work; the timeline is the floor when the app hasn't run all day.

---

## Part 2 — Live Activity for the running session

### Setup

The iOS target uses `GENERATE_INFOPLIST_FILE: true`, so this is one line in
`project.yml`:

```yaml
INFOPLIST_KEY_NSSupportsLiveActivities: "YES"
```

The UI lives in the same widget extension — one extension, both features.

### Shape

```swift
struct SessionActivityAttributes: ActivityAttributes {
    // Fixed for the life of the session.
    let typeId: String
    let typeName: String
    let icon: String
    let colorHex: UInt32
    let mode: SessionMode
    let startDate: Date

    struct ContentState: Codable, Hashable {
        var targetEndDate: Date     // moves on +5m / -5m / retime
        var totalDuration: TimeInterval
        var isOvertime: Bool
        var posturePhase: PosturePhase?
        var postureSwitchesAt: Date?
    }
}
```

Again: **no `remaining` field.** `targetEndDate` plus `ProgressView(timerInterval:)`
means +5m is *one* update and the clock stays right for the next five minutes
without another.

### What it shows

**Lock Screen / banner** — the `ActiveSessionBar` compressed: full-width
progress bar in the type's colour, type icon and name, the countdown, and
"until 8:45" on the right. Past target it goes `Theme.statusWarn` amber and
reads "+12m over", exactly as the bar already does.

**Dynamic Island**
- *compact leading* — the type icon in its colour
- *compact trailing* — the countdown
- *minimal* — the icon inside a progress ring
- *expanded* — progress bar, name, "until 8:45", and the control chips

**The sit/stand switch is the best reason to build this.** `PosturePhase`
prompts are the one thing in Cadence that genuinely needs to interrupt you, and
a Live Activity with an alert configuration is a better vehicle for it than the
banner notification `NotificationService.sendPostureSwitch` posts today. The
expanded view's primary button becomes "Stand up" / "Sit down" — which is
already what `sessionControlChips` promotes mid-session.

### Honest limits

- **Starting needs the foreground.** iOS won't let a background app start a
  Live Activity. Push-to-start tokens exist (iOS 17.2+) but need an APNs
  server; CloudKit subscriptions can't do it. **So: a session started on the
  Mac will not raise a Live Activity on a locked phone.** It appears the next
  time the phone app is opened. Worth knowing before this gets sold as
  cross-device.
- **Updating needs the app alive.** Set `staleDate = targetEndDate` and give the
  stale view something honest — "Session ended · open Cadence to log it" —
  rather than letting a dead countdown sit at 00:00.
- **Dismissal.** End the activity with `.after(targetEndDate + grace)` so an
  overrun session stays visible through its overtime, which is when the user is
  most likely to act on it.
- **iPad** doesn't show Live Activities on iPadOS 17. Don't gate anything on it.

### Where it hooks in

Exactly where `persistActiveSession()` already is — start, update, end,
including `adoptRemoteSession`. One call site, and cross-device adoption comes
along for free.

---

## Part 3 — the Mac menu bar

> **One thing to confirm:** "the top bar on the Mac" reads as the **menu bar
> extra** (the icon + timer in the system bar), which already exists and
> already shows a single line of text when clicked. If you meant the app
> window's own header row — the Day/Week/Month/Year tabs — say so; that's a
> different and smaller piece of work.

### Today

`CadenceApp.macScene` builds a `MenuBarExtra` in the default `.menu` style. Its
label is the type icon plus `mmss`; clicking it opens a system menu whose entire
content about the running session is one disabled line:

```
Focus: 24:31
─────────────
Open Cadence ⌘O
─────────────
Quit Cadence ⌘Q
```

### Proposal: `.menuBarExtraStyle(.window)`

That one modifier turns the menu into a real SwiftUI popover, and the app is
already built to fill it:

- `SessionProgressBar` is a standalone view, shared by the bar and the expanded
  page — drop it straight in.
- `sessionControlChips(state:config:)` is deliberately a **free function rather
  than a view** so its chips stay separate subviews. `-5m`, `+5m`,
  `Switch`/`Stand up`, `End` work in the popover with no changes at all.
- The idle case is `ActiveSessionBar.idleRow`'s content: "No Session Active",
  the suggestion chip in its type colour, and New Session.

So the popover is roughly: type chip + name + countdown / progress bar /
control chips / a rule / today's goal bars / the next calendar event from
`calendarService.nextEvent` / Open + Quit.

The natural refactor is to lift the bar's running and idle content into a
shared `SessionSummary` view used by **three** places — the in-app bar, the
menu bar popover, and (compiled into the extension) the widgets. Three
consumers is the point at which that extraction pays for itself.

### Tradeoffs of `.window`

- No automatic `⌘Q` / `⌘O` menu items — keep them as explicit buttons with
  `.keyboardShortcut`, which the current code already does.
- No secondary (right-click) menu; `.menu` style gets one free. If a right-click
  menu matters, that means hand-rolling `NSStatusItem`, which is a much larger
  change. Probably it doesn't.
- The popover only renders while open, and `TimerEngine` ticks at 0.25s
  regardless, so the clock is live the moment it opens. No extra machinery.

### A small bug worth fixing on the way past

`AppState` sets the menu bar text with `TimeFormatting.mmss(timerEngine.remaining)`,
but `sessionClockText` — the app's own clock formatter — rolls over to
`h:mm:ss` past an hour. A 2-hour session therefore reads **`120:00`** in the
menu bar and `1:59:47` everywhere else. `Constants.Duration.sessionPresets`
goes up to 120, so this is reachable with the stock presets. Use
`sessionClockText` in both places.

---

## Suggested order

1. **App Group + `WidgetSnapshot` + `WidgetBridge`.** The gate. Nothing else
   starts until a second process can read the day.
2. **Menu bar popover.** No new target, no new entitlement, reuses views that
   already exist. Days, not weeks — and it's the ask that pays off every hour
   rather than once a day.
3. **Widget extension, read-only**, with a first pass at **A2 (goal bars)**,
   **H7 (habits + sessions)** and **D1 (the Week card)** — one per size,
   deep-linking rather than interactive. H7 over C1 for the medium slot: it
   covers both halves of the app, and C1's week ribbons are already the top
   third of D1.
4. **Live Activity**, hooked to `persistActiveSession()`.
5. **Accessory + StandBy** families, with the monochrome treatment (C4's
   density encoding is the model).
6. **Habit ticking, interactive** — `Toggle(isOn:intent:)` writing straight to
   `HabitStore`. No queue needed, and it's what makes H1/H8 worth having.
7. **The command queue**, then Start / +5m / End in place — the part that has to
   respect sync invariant #1.
8. Once the floor is iOS 18: a **Control Center control** to start the
   suggested session, which is the natural end point of A3.

## Open questions

- Menu bar extra, or the in-app header? (see Part 3)
- Fixed-dark widgets, or build out a light palette?
- Is the weekly widget about **sessions** (ribbons, type totals) or about
  **habits** (grid, streaks)? Having drawn both, the honest answer is that at
  medium it doesn't have to choose — **H7** fits both halves on one card, and
  that's the shape I'd build first. The question only really bites at *small*,
  where A1/A4 and H1/H2 are genuinely different widgets and the user should
  get to pick which they place.
- Should widgets be configurable per session type? Types are user-editable, so
  that means an `AppEntity` + `EntityQuery` reading the snapshot — not hard,
  but it's the difference between one widget and a widget family.
