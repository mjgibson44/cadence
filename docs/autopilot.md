# Autopilot — a day that runs itself — exploration

The ask, in the user's words, boiled down:

1. **Notice the day starting.** The first time I'm at the computer in the
   morning, Cadence should know, and offer (or just start) the day.
2. **Show a plan for the day** built from my ideal day *and* my calendar.
3. **Run the plan.** Keep a focus session going, remind me to sit/stand, put
   the workout, lunch and wrap-up where they belong, and plan around meetings.
4. **Real breaks.** 5 minutes of doing nothing, and actually block work during
   them.
5. **Learn.** Over time, work out what my best day looks like and adjust to it,
   so I'm not doing all of this by hand.

Nothing here is built yet. This is the design space, the order to build it in,
and the traps worth knowing before any of it is written.

Written 2026-09-29 against `sao-tome`.

---

## We've been here before: why the last auto mode was removed

Cadence already had an **Auto Mode**: `30bb33d` (May 2026) added a
`ScheduleGenerator` that laid the whole day out in advance (calendar events,
lunch near noon, focus and breaks alternating), plus pin-and-fill repacking
whenever you edited it. `ab645ec` (Aug 2026) deleted it in favour of today's
`suggestedNextSession()`, which only ever looks one step ahead.

The commit doesn't say why, but the shape of the old code does. A schedule that
has to stay *true* has to be repacked every time reality drifts: a late start,
an overrun, a skipped break, a meeting moved. And the person repacking it was
the user, through drag-and-drop and inline edits. That's the "too much manual"
feeling, just moved somewhere else.

**The design principle this plan is built on:**

> **Plan the whole day, commit to one block at a time.** The plan is a
> *forecast*, recomputed from scratch whenever anything changes. The user never
> edits the forecast to keep it true. Only the *next* block is ever acted on.

The old generator is still useful as raw material (`git show
ab645ec^:Cadence/Services/ScheduleGenerator.swift`), but it should come back as
a pure function that is re-run, not as a stored schedule to maintain.

### Why it didn't feel smart

Reading the old code, the scheduler knew very little:

- **It filled minutes, not intentions.** Its only inputs were goal minutes
  remaining per type and "lunch near noon". It didn't know the workout matters
  more than the third focus block, that lunch belongs *after* the workout, or
  that mornings are your best focus hours. So whenever something had to give,
  it gave way arbitrarily.
- **It adapted by shuffling, not by re-deciding.** The schedule was a stored
  array with a `currentIndex` cursor. A manual session was inserted and the
  rest "repacked in array order". A conflict just pushed everything later,
  instead of asking what the day should become now.
- **It never looked ahead.** It didn't notice that the afternoon is wall-to-wall
  meetings, so the workout has to happen this morning or not at all.
- **It never learned.** Day 100 was planned exactly like day 1.
- **It changed things silently, or not at all.** There was no "I moved your
  workout because Design Review was added", so you couldn't trust it and ended
  up managing it by hand.

Part 3 ("Adapting when the day changes") and Part 6 (learning) exist to fix
exactly these five points.

---

## What already exists to build on

| Need | Already in the app | Gap |
|---|---|---|
| Know you're at the computer | `IdleNudger` reads `CGEventSource.secondsSinceLastEventType`, and it works in the sandbox | Nothing detects the *first* activity of the day |
| Working hours | `PreferencesStore.workdayStartMinute/EndMinute`, `isWithinWorkday` | One window for every weekday; no concept of a day's *shape* |
| Next thing to do | `AppState.suggestedNextSession()`: goal-balancing, calendar-aware, one step ahead | No workout-by-11, no lunch-after-workout, no whole-day view |
| Calendar | `CalendarService.timedEventsToday`, `onTodayEventsChanged` hook (currently unused) | That hook is exactly the replan trigger we need |
| Sit/stand | `SitStandManager` over `PostureState`, a single *daily* clock shared across focus sessions | Only runs while a `sitStandEnabled` session runs, which is fine if autopilot keeps one running |
| Blocking | `WebsiteBlocker` serves `{active, sites}`; the Safari/Chrome extensions block whatever `sites` says | Only "block distractions during focus"; no "block work during breaks" |
| Wake time | `SleepEntry.wakeMinutes` | Manual entry only |
| What the day felt like | `SessionReflection.notes` and `SleepEntry.notes`, now all free text (#32) | Unreadable to code, but ideal input for an LLM |
| What actually happened | `DailyStats.sessionLog` | Nothing records **what was planned vs. what happened**, or which prompts were accepted or dismissed. That's the missing training data. |

---

## Part 1 — Detecting "the day has started" (macOS)

### Signals

| Signal | API | Sandbox? | Notes |
|---|---|---|---|
| User input after a long gap | `CGEventSource.secondsSinceLastEventType` (already used) | ✅ | The core signal |
| Display/system wake | `NSWorkspace.didWakeNotification`, `screensDidWakeNotification` | ✅ | Good trigger to *check*, not proof of presence (Power Nap, a bumped mouse) |
| Screen unlocked | `DistributedNotificationCenter` `com.apple.screenIsUnlocked` | ⚠️ verify | Strongest "a human is here" signal if it's delivered to a sandboxed app |
| App running at all | `SMAppService.mainApp.register()` (launch at login) | ✅ | **Required.** Autopilot can't notice a morning it isn't running for. Not present today. |

### Rule

A `DayStartDetector` (a sibling of `IdleNudger`, sharing its tick) fires once
per calendar day when:

- no day has been started yet today, **and**
- it's after an earliest plausible start (e.g. 5am, a setting), **and**
- there's been a gap of ≥ N hours with no input (so an all-nighter doesn't count
  as a new day), **and**
- input is *sustained*: active in at least 2 of the last 3 minutes. One bumped
  mouse is not a morning.

It then records the detected start (this becomes learning data, see Part 6) and
brings up the **Morning card** (Part 3).

### iPhone

No system-wide input signal. Options, cheapest first: the sleep entry's wake
time, a "Start my day" widget button (the widget command queue already exists),
a Shortcuts/App Intent that a personal automation fires on alarm-stop. Keep the
phone a *mirror* of a day the Mac is piloting (see Traps).

---

## Part 2 — The ideal day, as data

Today's "shape of the day" is spread across goals per type
(`dailyGoalMinutes`), a workday window, and block lengths. The asks need one
more thing: **ordering and anchors** ("workout *by* 11", "lunch *after* the
workout").

```swift
/// A day as you'd like it to go, independent of what the calendar says.
struct DayTemplate: Codable, Identifiable {
    var id: String
    var name: String                 // "Workday", "Light Friday"
    var weekdays: Set<Int>           // which days it applies to
    var start: MinuteOfDay           // 8:00. Also the fallback if no start is detected.
    var end: MinuteOfDay             // wrap-up finished by 16:30
    var blocks: [TemplateBlock]      // the ordered anchors
    var rules: DayRules              // what fills the gaps
}

struct TemplateBlock: Codable, Identifiable {
    enum Placement: Codable {
        case window(earliest: MinuteOfDay, latest: MinuteOfDay) // workout 10:30–11:30
        case after(blockId: String, gapMinutes: Int)            // lunch right after workout
        case atEnd                                              // wrap-up
    }
    var id: String
    var typeId: String               // an existing SessionTypeConfig id ("move", "needs")
    var placement: Placement
    var minutes: Int
    var minMinutes: Int              // how far it may shrink before it's dropped/moved
    var priority: Int                // which anchor gives way first on a busy day
}

struct DayRules: Codable {
    var fillTypeId: String           // "focus": what the gaps become
    var focusBlockMinutes: Int       // 50
    var microBreak: MicroBreak?      // every 50m of focus → 5m of nothing
    var meetingBufferMinutes: Int    // leave 5m before meetings
    var minUsefulGapMinutes: Int     // don't schedule focus into a 10m sliver
}
```

Your example day, expressed:

```
Workday (Mon–Fri) 08:00 → 16:30
  workout  move   window 10:30–11:30  60m (min 30)   priority 1
  lunch    needs  after workout +0m   45m (min 20)   priority 2
  wrap-up  focus  atEnd               15m
  rules: fill with Focus in 50m blocks, 5m "nothing" break every 50m,
         5m buffer before meetings
```

### Editing it: a list first, text as an optional shortcut

**Recommendation: a short list of "ideal times" is the source of truth.** Text
is an optional way to *fill in* the list, never a second place the day lives.

```
IDEAL DAY · Weekdays
  Start            8:00
  Workout         11:00   60m   flexible ±30m
  Lunch       after workout 45m
  Wrap up          4:15   15m
  End              4:30
  + Add something           (walk the dog 3:00, school pickup 3:30…)

BETWEEN THOSE
  Focus blocks     50m
  Break            5m every 50m of focus
  Sit / stand      50m / 10m        (the existing setting, linked here)

  ✎ Describe it instead…
```

Why a list and not text:

- **The planner needs the fields anyway.** A list maps one-to-one onto
  `DayTemplate`, so nothing can be misread. Text always goes through
  interpretation, and "by 11" could mean an ideal time, a deadline, or
  "roughly".
- **Learning has somewhere to land.** When 6B notices the workout drifts
  later, it shows up *on the row*: "Workout 11:00 · you usually go at 11:20 ·
  Update?" With prose, the app would have to rewrite your sentence, which is
  awkward and hard to trust.
- **Changing one thing is one tap**, not re-reading and re-editing a paragraph.
- **It's how the rest of the app already works.** Settings and onboarding use
  `SettingTimeRange`, `SettingStepper` and the `TimeOfDay` minute-of-day
  helpers, and those are exactly the controls these rows need.

**"Ideal time" plus "how flexible" is the whole mental model.** Each row is an
ideal time and a flexibility (exact, ±15m, ±30m, ±1h, "anytime in the
morning"). Internally that becomes the `window(earliest:latest:)` placement,
but nobody has to think in windows. Lunch offers a choice between a time and
"right after [item]". That covers your example day without anything more
elaborate.

**Don't duplicate what already exists.** Start and End *are* the existing
`workdayStartMinute` / `workdayEndMinute` (the idle reminder's window, already
asked for in onboarding). Sit/stand *is* the existing ratio setting. The list
shows and edits them; it doesn't create parallel copies that can disagree.
Onboarding's workday step can grow two optional questions ("Do you work out on
workdays? When, ideally?" and "When's lunch?") and the first template exists
from day one.

**Text as an optional addition.** "✎ Describe it instead…" opens a box: "I
start at 8, work out around 11, lunch after, wrap up by 4:30". The on-device
model turns it into the same list, and you see the rows fill in and confirm
them. It's a shortcut, and the list is still what gets saved. Anything the
text says that the list can't hold ("no meetings on Fridays") is shown back as
"Couldn't use: …". Collecting those tells us which rows to add next.

Start with **one day type (Home)**, and add others (Office) as described in
Part 2½. Day types are chosen per day, not fixed to weekdays, because office
days don't always fall on the same weekday.

Drawing the template on the 24h grid is possible later, but it isn't needed:
the list is faster for the handful of anchors a day actually has.

**Sync:** unlike `PreferencesStore` (deliberately per-machine), a template
describes *you*, so it should sync. Use the timestamped-record-plus-tombstone
pattern `SessionTypeStore` already uses.

---

## Part 2½ — Days that don't follow the usual path

Three kinds of exception, each handled differently:

| Case | What's different | Handled by |
|---|---|---|
| **Office day** | No workout, no standing desk, maybe a commute | A second **day type**, chosen or predicted each morning |
| **Out for an appointment** (travel, doctor) | A few hours gone, the rest of the day normal | An **"Out" span**: a hard block the planner routes around, with autopilot paused inside it |
| **Just a weird day** (travel, sick, moving house) | Nothing about it is representative | **Pause** or mark it **unusual** |

### Day types: more than one ideal day

The ideal day from Part 2 becomes one of a few **day types**. Each is the same
list, with a few more switches:

```
HOME DAY (default)                 OFFICE DAY
  Start       8:00                   Start       9:00
  Workout    11:00  ±30m             (no workout)
  Lunch   after workout               Lunch      12:30  ±30m
  End         4:30                   End         5:00
  Sit / stand   on                   Sit / stand   off   ← no standing desk
  Break overlay on                   Break overlay gentle
```

- **Sit/stand per day type.** Today, sit/stand is on or off per *session type*
  (`sitStandEnabled`). A day type with sit/stand off overrides that for the
  whole day: no posture prompts, and no standing time expected. It's the day
  type that decides, not the machine, because a laptop is the same machine at
  home and in the office.
- **Anything else that depends on where you are** (break strictness, blocked
  sites) can be a per-day-type switch later. Start with sit/stand and the
  anchors.
- **"Office day" is just a name.** The same mechanism covers "Light Friday" or
  "Conference day" if they ever come up.

### Which type is today?

The morning card leads with it, **pre-picked, one tap to change**:

> **Home day** ▾ · 8:00 → 4:30 · Workout 11:00 · 3 meetings

The pre-pick comes from, strongest first:

1. **The calendar.** `CalendarService` already fetches `allDayEventsToday`, and
   nothing uses it yet. An all-day event called "Office" (or any title or
   calendar you map to a day type) settles it. If your work calendar publishes
   a working-location entry as an all-day event, that works with no extra
   effort, but check how yours shows up through EventKit first.
2. **Your pattern.** If Tuesdays and Thursdays have been Office days for the
   last few weeks, predict Office on the next Tuesday.
3. **The default** (Home day).

A wrong guess costs one tap, and the tap is itself a signal that improves the
pattern guess.

### Reading what each calendar event *is*

Today every timed event is treated the same way: as a Meeting. The Day grid
draws it grey, and `suggestedNextSession()` offers "Meeting until *Dentist*
ends". The app reads only an event's title, start and end. It doesn't skip
events you've declined or marked *free*, and never looks at where an event is.
Knowing what each event is makes the plan much smarter.

**What an event can be, and what the planner does with it:**

| Kind | Example titles / signals | Planner does |
|---|---|---|
| **Video/desk meeting** | Has a Zoom/Meet/Teams link in `url`, `location` or `notes`; attendees | Hard block, Meeting session, sit/stand keeps running (a good time to stand) |
| **In-person meeting** | Work calendar, no video link, a room in `location` or a room resource among the attendees | Hard block, and a weak hint toward an **Office day** |
| **Appointment (out)** | "Dentist", "Dr. Patel", "Haircut", "Car service"; a street address in `location` | **Out span** + travel buffer on each side; autopilot paused |
| **Travel** | "Flight to…", "Train", airline confirmation text | Out span; suggest marking the day **unusual** |
| **Workout** | "Gym", "Run", "Climbing", "PT" | **Satisfies the workout anchor**, so no second workout is planned; lunch follows it |
| **Meal** | "Lunch with Sam" | Satisfies the lunch anchor |
| **Focus hold** | "Focus time", "Deep work", "No meetings" | **Not a meeting.** Autopilot runs Focus in it, with site blocking |
| **Day marker** (all-day) | "Office", "In office", "OOO", "Vacation" | Picks the day type, or **Off today** |
| **Ignore** | Declined, marked *free*, birthdays, holidays, FYI entries | Doesn't block time at all |

**How to classify, cheapest first:**

1. **Structural signals (plain code, instant, testable).** These catch most
   events without reading the title at all. EventKit already exposes them:
   - your own response (`attendees` → `isCurrentUser` → `participantStatus`;
     declined means ignore)
   - `availability` (*free* means ignore)
   - `isAllDay`
   - `url`, and whether `location` looks like a meeting link, a room, or a
     street address (`structuredLocation` has coordinates when there is one)
   - attendee count, and which calendar it's on (work vs. personal)
2. **Your own mappings.** Once you've said "Dentist" is an appointment, every
   event with that title (normalised: lowercased, dates and names stripped)
   gets that answer, with the travel buffer you chose. Recurring events and
   repeat places make this cover more every week.
3. **The on-device model**, only for what's left. A `@Generable` enum of the
   kinds above, given just the title, location and calendar name, runs on the
   8K on-device model. Cache the answer per event identifier and title, so each
   event is classified once. **Nothing leaves the Mac**: calendar data never
   needs Private Cloud Compute.

**Correcting it is the learning loop.** In the morning card, each event shows
its kind as a small chip ("Dentist · Out · 30m travel"). Tapping it lets you
change the kind, and that correction becomes a mapping (step 2), so you only
correct a given title once. Low-confidence guesses show a "?" chip rather
than silently acting on a guess.

### Your calendars, defined once

The cheapest signal of all is **which calendar an event is on**. So each
calendar gets a **role**, set once in setup and editable in Settings:

| Role | Its events are treated as | Examples |
|---|---|---|
| **Work** | Meetings by default; rooms suggest an Office day; video links mean at the desk | Company Google/Exchange calendar |
| **Personal** | Appointments (out) by default, unless there's a video link; workouts and meals recognised | iCloud "Home", personal Gmail |
| **Shared / family** | Context only: shown faintly on the grid, never blocks your time *unless you're an attendee* | Partner's calendar, kids' school |
| **Don't use** | Not read at all | Holidays, birthdays, subscribed sports fixtures |

**This replaces today's on/off switch rather than sitting beside it.** The
Settings Calendar section currently lists every calendar with an on/off toggle
(`selectedCalendarIDs`, where empty means "all"). That becomes a role picker on
the same row: *off* is simply **Don't use**. Migrating is lossless: a calendar
that was off becomes Don't use, and a calendar that was on gets a guessed role
(below).

**Pre-filled, so setup is a glance, not a chore.** EventKit tells us enough to
guess nearly every role:
- `EKCalendar.type == .birthday` or `.subscription` → **Don't use** (holidays,
  birthdays, sports fixtures)
- `.exchange`, or a source account on a company domain → **Work**
- iCloud / personal Gmail sources → **Personal**
- a calendar shared *to* you whose events you're never an attendee of →
  **Shared**

You review a pre-filled list and fix one or two, rather than labelling each
calendar from scratch.

**In setup:** onboarding currently asks for calendar access only after its last
step, deliberately, so the system prompt never appears without an explanation.
A **Calendars** step keeps to that intent: it explains *why* first ("so your day
can be planned around meetings and appointments"), then has a **Connect
calendar** button that raises the permission prompt right there, then shows the
pre-filled role list. It sits next to the rhythm step, where the ideal day
(Part 2) is set up. Skipping or denying is fine: the step points to Settings,
and the morning card offers it once later.

**In Settings:** the same list, plus:
- **Per-title rules you've taught it** ("Dentist → Out, 30m travel"), listed so
  they can be edited or removed. These are the corrections from the morning
  card, made visible.

Roles and title rules describe *you*, not the machine, so they sync with day
types and templates. Calendar identifiers can differ between the Mac and the
phone, so match on account + calendar title when applying a role from the other
device.

**Office days need no setup.** The day-type pre-pick already has what it
needs: your one-tap choice each morning, and the weekday pattern those taps
build up. If today's Work meetings are mostly in rooms (a room resource
attendee, which Google and Exchange add when a room is booked), that nudges
the guess toward Office. It stays a nudge, not a decision, because rooms get
booked for hybrid meetings you join from home. Nobody enters an office
address.

### Out for part of the day

"I'm out 1:00–3:30" should take one action: from the morning card, the menu
bar, or, most often, **automatically**, when the classifier above marks an
event as an appointment or travel.

- The span becomes a **hard block**, like a meeting, with an adjustable travel
  buffer on each side (e.g. 30m, remembered per place).
- **Autopilot is paused inside it:** no idle nudges, no auto-started sessions,
  no posture prompts.
- **When you're back** (the first sustained input after the span, or the span's
  end), the rest of the day replans. The workout that didn't fit before 1:00
  might move to 4:00, or be skipped with a note.

### Pause, and "today is unusual"

Two switches, both one tap in the morning card and the menu bar:

- **Pause autopilot** for an hour, until a chosen time, or for the rest of today.
  Cadence behaves like the app does now (manual sessions, suggestions
  available) and resumes on its own. **Off today** (sick, holiday) also silences
  the idle reminder until tomorrow. That fills the gap the old auto mode's
  "End Day" used to cover, which no longer exists.
- **Mark today unusual.** Autopilot can carry on, but the day is kept out of
  learning (below). This should also be available **after the fact** from the
  Day page ("Mark as unusual"), because you often only know a day was weird once
  it's over.

**Let Cadence notice for you.** If a day departs a long way from its plan (no
activity 10:00–2:00 on a Home day, the workout never happened, twice the usual
meeting time), ask once at wrap-up or the next morning: "Yesterday looked
different from usual. Leave it out of learning?" One tap. Nothing you
have to remember to do.

### Recording it

One small record per day, keyed by date like `SleepEntry` and synced the same
way:

```swift
struct DayContext: Codable {
    var dateKey: String                 // yyyy-MM-dd
    var dayTypeId: String               // "home", "office"
    var chosenBy: Source                // .calendar / .pattern / .default / .manual
    var outSpans: [DateInterval]        // appointments, travel
    var pauses: [DateInterval]          // autopilot paused
    var unusual: Bool                   // excluded from learning
    var note: String                    // optional: "flew to Denver"
}
```

History is untouched: sessions logged on an unusual day still appear in the Day
view and the 10d/30d/All summaries. `DayContext` only decides what *learning*
reads.

---

## Part 3 — The planner, and the morning plan

### A pure function

```swift
enum DayPlanner {
    static func plan(template: DayTemplate,
                     events: [CalendarSpan],       // timed events, all-day ignored (as today)
                     log: [SessionEntry],          // what's already happened today
                     active: Session?,
                     learned: LearnedParameters,   // Part 6B's output; defaults on day one
                     now: Date) -> DayPlan
}

struct DayPlan: Codable {
    var blocks: [PlannedBlock]       // start, end, typeId, source (.calendar/.anchor/.fill/.microBreak)
    var conflicts: [PlanConflict]    // "Workout can't fit 10:30–11:30: standup + 1:1"
    var generatedAt: Date
}
```

Pure and `Date`-injected like `PostureState`, so it gets the same tests-first
treatment (`DayPlannerTests` with fixture calendars).

### Algorithm: generate candidates, score them, pick the best

A single greedy pass is what made the old scheduler brittle: the first
placement wins, whether or not it was a good one. Instead, generate a handful
of candidate plans (each anchor tried in its best few slots, at full or reduced
length) and **score** each against an explicit objective. The day is small
(tens of blocks in 5-minute cells), so brute-forcing a few hundred candidates
per replan is instant.

Hard constraints (a candidate that breaks one is discarded):
calendar events plus buffer, no overlaps, `after` ordering (lunch after
workout), nothing before now, nothing past `template.end` except by choice.

Soft costs (lower is better), each weighted:

| Cost | What it encodes |
|---|---|
| **Anchor displacement** × priority | Workout at 12:30 when you wanted 10:30–11:30 costs more than a focus block moving |
| **Anchor shrink / drop** × priority | Dropping the workout is the most expensive thing the planner can do; shortening it is cheaper |
| **Focus in off-peak hours** | Deep work placed outside your learned best hours (6B) |
| **Fragmentation** | Focus chopped into slivers between meetings; prefer one 90m block over three 30m |
| **Continuous focus without a break** | Enforces the micro-break rule softly around meetings |
| **Churn vs. the current plan** | Moving blocks you've already seen costs something, so the plan adapts without jittering |

The first five costs are what make the plan *smart*. The churn cost is what
makes it *calm*. The weights start hand-tuned and are exactly the knobs that 6B
learns from how you respond.

Any anchor that can't be placed produces a `PlanConflict` with the
best-scoring fixes attached ("move workout to 12:30", "shorten to 30m", "skip
today"). It is never dropped silently.

The past is sacred: only `now` onward is planned, and what's in the log stays in
the log.

---

## Part 3½ — Adapting when the day changes

"Adapt" means **re-deciding the rest of the day with the same objective, every
time the inputs change**, not nudging a stored list. Because the planner is a
pure function of (template, calendar, log, now, learned parameters), adapting
is just calling it again. There's no separate "adaptation logic" to get wrong.

### Triggers (none of them need you)

- `calendarService.onTodayEventsChanged`, which already exists and is unused
  today. A meeting added, moved or cancelled replans within a minute.
- A session ends early or late, is extended, or is skipped.
- Away detection: you left for 40 minutes unplanned.
- The Mac wakes mid-plan: replan from now, and never start blocks
  retroactively.
- Day start was detected later or earlier than the template assumed.
- The template or learned parameters change.

### What that looks like

| Change | Old auto mode | Adaptive planner |
|---|---|---|
| Meeting booked 10:30–11:30, over the workout | Workout pushed later along with everything after it | Workout moves to 9:30 (before the meeting, still "by 11"), and the focus block before it shrinks. Lunch follows the workout. |
| Afternoon fills with meetings | Nothing, until you hit them | Looks ahead: the only workout slot is this morning, so it's protected now |
| Meeting cancelled | Hole left in the schedule | The gap becomes focus (or a longer lunch if focus is already on target) |
| You started at 9:10, not 8:00 | Everything shifted by 70 min, including lunch | Anchors hold their windows; the lost time comes out of focus fill, then the lowest-priority anchor |
| Focus ran 25 min over | Cursor behind; next entries late | Next micro-break still happens (it's a rule, not a slot); the rest of the day re-scores |
| Away 12:04–12:51 unplanned | Session kept counting | "Was that lunch?" One tap, lunch is marked done, the afternoon replans |
| Short night (from SleepStore) | Same day as always | Longer breaks, deep work shifted later, an honest "lighter day" plan |

### Tell me what changed, and why

Every replan diffs against the previous plan. If something you've seen moved,
show one line: **"Moved Workout 10:30 → 9:30 because *Design Review* was
added. Undo"**. The diff is computed in code, so it's always accurate. An LLM
can make the wording nicer (6C), but it's never needed to *know* what changed.

"Undo" pins that block where it was, and replans around the pin. That pin is
also a learning signal: if you keep undoing a particular kind of move, the
weight behind it is wrong.

### Adapting across days, not just within one

Within-day adaptation is replanning (this part). Across-day adaptation is the
learning in Part 6: start times, block lengths, peak hours, anchor windows and
the cost weights themselves shift based on what you actually do and what you
undo. Together these are what make day 100 better than day 1.

Keep `PlannedBlock` ids stable across replans (derived from template block ids
or event ids) so the UI can animate a block *moving*, not vanish and reappear.

### Showing it

- **Morning card** (on day-start detection, or opening the app before the first
  session): the plan as a vertical timeline, conflicts at the top with one-tap
  fixes, and one button: **Start my day**. Optionally auto-starts after a
  countdown (Part 4).
- **Day grid:** the grid already draws upcoming calendar events as lighter
  placeholder cells; add planned blocks as dimmed cells in their type colour,
  fading block by block as they're lived through (the same rule the calendar
  placeholders follow).
- **Menu bar / widget:** "Next: Workout 10:40". `WidgetSnapshot` already carries
  a `suggestion`; the plan becomes its source.
- **`suggestedNextSession()`** becomes "the next planned block, if there is a
  plan", with today's heuristic as the fallback. Everything that already reads
  a suggestion (idle bar, completion card, widget) gets the plan for free.

---

## Part 4 — Autopilot: running the plan

> **Revised after first use (2026-10-01): the app guides, you act.** Sessions
> never start, switch or end by themselves. The countdown and auto-start
> levels below were replaced by one level, **Prompt me**: 30 seconds before
> each change a panel comes up in the top-right of the screen ("Break in
> 0:24", "Workout is due", "Time to leave for “Dentist”"), then waits at
> "Time for a break" until you press Switch now, +10m or Skip. A session you
> keep going stays what it is, into overtime. Two things still happen without
> a press, both about the record rather than the session you're in: a focus
> session ends at your last keystroke after 10 minutes away, and coming back
> asks what the time was.
>
> **Ending the day (2026-10-02).** "End my day" (in the + menu, the menu bar
> and the morning sheet) logs and stops whatever's running, drops the rest of
> the plan, and keeps Cadence quiet until tomorrow, then shows a wrap-up of
> today's time with an optional "How was today?" note. Whatever was still
> planned just didn't happen; nothing is marked as missed. "Resume my day"
> undoes it. At the planned end of the day, "Your day is done" offers End my
> day or Keep going, which isn't asked again that day.

A `DayPilot` service, same shape as `IdleNudger` (a 1-minute tick, reading
`PreferencesStore` each tick), with one setting and four levels:

| Level | Behaviour |
|---|---|
| **Off** | Today's app |
| **Suggest** | Plan shown; next block offered in a banner. You press Start. |
| **Auto-start with undo** *(recommended default)* | At each block boundary: "Focus starts in 30s · Skip · +10m", then it starts. |
| **Full auto** | Starts silently; a notification says what changed |

"Default to acting, make undo cheap" is the core of *less manual*. The user's
job goes from starting every session to occasionally vetoing one.

**Behaviours inside autopilot:**

- **Transitions.** Today a finished session sits in overtime until you act
  (`beginOvertime`). Under autopilot, after a short grace (say 2 min, or "wait
  until I stop typing"), roll into the next planned block. Overtime becomes
  the exception, not the default.
- **Meetings.** Auto-start a Meeting session at event start and end it at event
  end, as the old auto mode did. Sit/stand keeps running, since Meeting has
  `sitStandEnabled`.
- **Away detection.** If there's no input for 10+ minutes during a focus block,
  end the session **at the last input time** (not now) and replan. This fixes
  phantom focus time and removes a manual "End" press. When you come back: "You
  were away 12:04–12:51. Was that lunch?" One tap logs it.
- **Sit/stand.** Mostly free: `PostureState` is already one continuous daily
  clock, so as long as autopilot keeps a focus-mode session running, the
  prompts keep coming. Two refinements: don't prompt a switch in the last 5
  minutes of a block, and optionally prefer standing during meetings.
- **One device pilots.** The Mac runs `DayPilot`; the phone shows the plan and
  the live session through the existing live-session sync (see Traps).

---

## Part 5 — Breaks that are actually breaks

The micro-break ("5 minutes of nothing") needs enforcement in layers, from
gentle to firm:

1. **Block work in the browser.** The extensions don't know what a session *is*;
   they block whatever `sites` the app serves. So "block work during breaks" is
   a server-side change only: give each session type its own site list (a
   "work" list for break types: GitHub, Linear, Gmail, Slack web, and so on)
   and serve the right one. **No extension change, no new permission prompt.**
2. **Cover the screen.** A borderless `NSWindow` per `NSScreen` at
   `.screenSaver` level, with `collectionBehavior = [.canJoinAllSpaces,
   .fullScreenAuxiliary]`, showing the countdown (and maybe a breathing
   animation). This is the Stretchly/LookAway approach, and it works inside the
   sandbox. Escape hatches: **Skip** (asks for a one-word reason, which is
   learning data) and **"1 more minute"** (once).
3. **Notice cheating.** During a "nothing" break, any input
   (`secondsSinceLastEventType` < 5s) means the break isn't happening: pause
   the break's countdown, and log it. Watching `NSWorkspace.frontmostApplication`
   (also sandbox-safe) lets the overlay re-raise if something steals focus.
4. **Native apps** (the Slack app, Xcode) can't be blocked from the sandbox. The
   overlay covers them anyway; if more is needed, an App Intent that switches
   a macOS Focus mode via Shortcuts is the sanctioned route.

**Never** start a break inside a meeting or mid-keystroke. Warn one minute ahead
("Break in 1 min, wrap up your thought"), and defer up to ~5 minutes while
input is continuous.

---

## Part 6 — Learning your optimal day

Three tiers. **Do them in order.** Each one depends on the one before, and most
of the value is in the first two. **6C is optional.** The day is fully
automatic and adaptive with 6A and 6B alone, and it's quite possible the
weekly review ends up changing little. Build it only if 6B's learning plateaus
and there's clearly signal left in the written notes.

### 6A — Record the right data (prerequisite, no AI)

The session log records *what happened*, never *what was offered and how you
responded*. Without that, nothing can learn. Add an append-only
`PilotEvent` log. **Built as a per-device file, not synced:** it grows every
day, and TestFlight builds currently sync through key-value storage, whose 1MB
cap is shared with the session log. The Mac, which does the planning, holds
nearly all of it anyway. `DayContext`, which is tiny, does sync.

The sketch below was the starting point; the shipped event set is in
`Cadence/Models/PilotEvent.swift`.

```swift
enum PilotEvent: Codable {
    case dayStartDetected(at: Date)
    case planShown(planId, blocks: [PlannedBlock])
    case planEdited(before, after)                  // what you changed in the morning
    case blockStarted(planned: PlannedBlock, actualStart: Date, how: .auto/.manual)
    case blockSkipped(PlannedBlock, reason: String?)
    case blockEnded(planned, actualEnd, how: .early/.onTime/.extended(minutes)/.away)
    case postureResponse(phase, .accepted/.snoozed/.ignored, latency)
    case breakInterrupted(inputAt: Date)
    case suggestionResponse(SessionSuggestion, .taken/.ignored/.other(typeId))
}
```

One catch: `recordSession` drops sessions under 120s, so an auto-started and
immediately-skipped block would leave no trace. That is exactly the case this
log needs to capture.

### 6B — Statistics and small bandits (on-device, no LLM)

Explainable, cheap, private. Each learns one parameter the planner reads through
`LearnedParameters`:

| Parameter | Learned from | Example output |
|---|---|---|
| Typical start time, per weekday | `dayStartDetected` (median / EWMA) | "You usually start at 8:12 on Tuesdays" |
| Focus block length | `blockEnded` early vs. extended vs. on time | You extended 7 of the last 10 50m blocks → try 60m |
| Sit/stand ratio | `postureResponse` | Stand prompts snoozed 60% of the time before 10am → start sitting-heavy, stand later |
| Best hours for deep work | Focus blocks by hour: completed vs. ended early | Put the longest focus blocks 8–10:30 |
| Anchor drift | Where workout/lunch *actually* happened | Workout drifts to 11:20 → move the window |
| Break compliance | `breakInterrupted`, skips | Micro-breaks skipped most afternoons → try 3m, not 5m |
| Planner cost weights (Part 3) | Undos/pins after a replan, morning `planEdited` | You keep pulling the workout back to the morning → raise its displacement weight |

For the parameters with a handful of sensible values (focus length 40/50/60/75,
break 3/5/10), **Thompson sampling** is the right tool. It's a few dozen lines
of Swift: each arm keeps a Beta(successes, failures), where success is "block
completed without an early abort or big overrun", and it mostly exploits the
best arm while occasionally trying another. Always surface *why* a parameter
changed, with a one-tap revert.

### Keeping odd days from teaching the wrong lesson

Everything 6B learns reads `DayContext` (Part 2½) first:

| Day / span | Counts toward learning? |
|---|---|
| Normal Home day | Fully, into **Home's** parameters |
| Normal Office day | Fully, but into **Office's own** parameters. An office start time never drags the Home start time later. |
| An "Out" span, or a pause | That span is skipped; the rest of the day counts |
| Day marked unusual (by you, or confirmed when Cadence asked) | Not at all |
| Autopilot off for the day | Not at all (nothing was planned, so nothing can be compared) |

So **learning is per day type**: each type has its own `LearnedParameters`.
Office days can't make the Home day's workout drift, and Office days still get
better at being Office days. A type with only a handful of days of data borrows
the Home values until it has its own.

**A safety net for days nobody flagged:** use robust statistics (medians,
trimmed means, a cap on how far one day can move a parameter) so a single
unflagged weird day barely registers. The Thompson-sampling arms can decay old
evidence slowly, so the ideal day tracks gradual change (a new job, a new
season) without lurching after one odd week.

### 6C — Where an LLM earns its place

LLMs are poor at time-slot arithmetic with hard constraints, and very good at
language and at synthesising messy notes. So **the planner stays
deterministic**, and the LLM *proposes structured edits* that the planner
validates. It never emits the schedule itself.

| Use | Input | Output (structured) | Cadence |
|---|---|---|---|
| **Describe your day** | "I start at 8, work out by 11, then lunch…" | a `DayTemplate` (JSON schema) → shown as a diff | on demand |
| **Morning brief** | plan, conflicts, yesterday's plan-vs-actual, sleep | 2–3 sentences + optional edit ops (`move`, `resize`, `swap`) | daily |
| **Replan by talking** | "dentist at 2, push the workout" (menu bar text field) | edit ops → planner re-runs | on demand |
| **Weekly review** | a week of reflections + sleep notes + 6A/6B stats | "what your good days had in common" + proposed template diff + parameter changes | weekly |

Of these, only **Describe your day** is likely to earn its keep early, and
even that is optional (see Part 2). The weekly review is an experiment. Since
#32 turned every entry into one box of free text, the reflections are rich but
unstructured, and a model *might* turn "felt foggy after the big lunch, great
focus after the run" into "shorter lunch, keep the workout before it". But 6B
already learns from what you *do*, which is usually more telling than what you
write. So treat the review as a cheap test (a few weeks, see whether you accept
its suggestions) and drop it if you don't.

**Which model: Apple's, everywhere.** As of the 27 releases (WWDC26), the
Foundation Models framework covers every use above with two tiers behind one
`LanguageModelSession` API:

| Tier | Context | Strengths | Use it for |
|---|---|---|---|
| **On-device** `SystemLanguageModel` | 8K tokens (`model.contextSize`; was 4K before 26.4), input + output combined | Free, offline, nothing leaves the Mac; guided generation (`@Generable`); tool calling | *Describe your day*, *Replan by talking*, tagging each reflection as it's saved, wording change notices |
| **Private Cloud Compute** `PrivateCloudComputeLanguageModel` | 32K tokens, with reasoning levels (`.light` … `.deep`) | Much better synthesis; Apple's PCC privacy model (prompts not stored) | Morning brief, weekly review |

How the weekly review fits in 32K: **pre-digest, don't dump.**

1. **When each reflection or sleep note is saved**, the on-device model turns it
   into a small `@Generable` record (energy, mood, mentions of food, sleep,
   exercise, what helped or hurt). That's a one-note, short-context job, and it
   runs locally.
2. **Code does the statistics.** Correlations such as "focus completion vs.
   workout-before-lunch" or "short sleep vs. afternoon early-ends" are
   arithmetic over the 6A log and those records. Neither model tier should be
   trusted to spot patterns in raw numbers.
3. **Private Cloud Compute gets the digest:** a week of per-day records, the
   computed findings, and the current template. That's a few thousand tokens.
   It writes the narrative and proposes a `@Generable` template diff.

This makes the architecture better, not just cheaper: each model does what it's
reliable at, and the facts come from code.

**Constraints to design around:**

- **OS and hardware.** Needs Apple Intelligence hardware (Apple silicon) with
  Apple Intelligence switched on, and the 27 OS family for Private Cloud Compute.
  The app targets macOS 14 / iOS 17, so wrap every AI feature in `if
  #available` plus an availability check, and make each one optional: the
  planner, autopilot and 6B learning never depend on a model.
- **Daily limits.** Private Cloud Compute is free to the developer (App Store
  Small Business Program, fewer than 2M first-time downloads) but rate-limited
  per user per day, with higher limits for iCloud+. One brief a day and one
  review a week is well within that, but handle "limit reached" by skipping
  the brief and falling back to the plain computed diff.
- **Verify before building:** whether Private Cloud Compute works for
  TestFlight/development builds, and whether the free tier needs Small Business
  Program enrolment in place first.
- **Privacy.** On-device stays on-device. Private Cloud Compute does leave the
  Mac, under Apple's verifiable no-retention model, which is a much easier
  story than a third-party API. Still show a one-time "summaries use Private
  Cloud Compute" note, and keep an on-device-only switch (which drops the
  weekly review to the 8K model, or off).

**Claude as an optional upgrade, not a dependency.** The same release added a
`LanguageModel` protocol, and Anthropic ships a Swift package that conforms to
it. Code written against `LanguageModelSession` can switch the weekly review to
Claude by changing the model argument. So starting Apple-only locks nothing in.
If Claude is ever used: authenticate with OAuth or a Keychain-stored key, never
a key in the binary, and expect per-token billing.

---

## Roadmap

Each phase is useful on its own, and each one feeds the next.

| Phase | Build | Done when |
|---|---|---|
| **0. Instrument** ✅ *built* | `PilotEvent` log (6A), local append-only JSONL; `DayContext` (Home/Office, unusual; synced) on the Day page; first-activity detection; launch at login | A week of real plan-less data (starts, posture responses, block ends) on disk |
| **½. Calendar events, properly** ✅ *built* | Calendar roles (Work / Personal / Shared / Don't use) replacing the on/off toggle, pre-filled from EventKit, in onboarding and Settings; skip declined and *free* events; classify with roles + structural signals + your title mappings; appointments show as "out" on the Day grid, focus holds stop being suggested as Meetings | The Day grid and "up next" stop misreading your calendar |
| **1. Template + planner** ✅ *built* | Ideal day per day type (Settings + optional setup step); `DayPlanner` (candidate-and-score, pure, tested); replans every minute and on every session/calendar/setting change; morning sheet as the day's first page, with the day type pre-picked (calendar → weekday pattern → booked rooms) and Home / Office / Different; plan on the Day grid and driving "up next"; sit/stand per day type. "moved X because Y · Undo" notices | You see a correct plan every morning, and it re-shapes itself sensibly when the calendar changes; you still start sessions yourself |
| **2. Autopilot** ✅ *built* | `Autopilot.decide` (pure) + a 5-second tick on the Mac; four levels (Off / Suggest / countdown / automatic); countdown banner with Start now, +10m, Skip, Pause; meetings start themselves, appointments end the session in time to leave; focus ends at your last keystroke after 10 minutes away, and time away is asked about on return; Pause for an hour / until / today; day types, sit/stand per day type; change notices with Undo (pins) | A normal day with ≤ 3 manual taps; an office day or an appointment takes 1 tap |
| **3. Breaks** ✅ *built* | Work sites blocked during a Break (extensions unchanged); full-screen overlay on every display with "1 more minute" (once) and "End break"; a break waits while you're typing (30s at a time, up to 5m); typing through a break is noticed and logged | Micro-breaks happen and are logged as taken/skipped |
| **4. Learn (stats)** ✅ *built* | `Learner` (pure) per day type over normal days only: focus length by Thompson sampling (seeded per day), anchor drift, usual start, stand-up and break suggestions; every finding has its reason, "Keep mine", or Apply / Not now; an odd day is noticed and asked about the next morning | Parameters move from defaults, with an explanation you agree with |
| **5. Optional: language** ✅ *built, on-device only* | "Describe it instead…" fills the list (Apple's on-device model, structured output, parsed and checked in code, "Couldn't use" said back, Undo); morning note on the morning sheet; "Your week" counted in code, written up on request. Weak-linked, hidden where the model isn't available | Keep each one only if you actually use it or accept its suggestions; otherwise delete it |

**Since removed.** The `Learner` (phase 4) went before the first App Store
release, and the on-device language features (phase 5) and the `PilotEvent`
log (phase 0) followed in November 2026: none had proved useful, and without
them Lantern uses no AI at all. `DayContext`, the day-start detection and the
day-type guess remain.

Phase 0 is small and should start now: every week it's delayed is a week of
learning data that doesn't exist.

---

## Traps

- **Two pilots.** If the Mac and the phone both ran `DayPilot`, both would start
  sessions. Only the Mac pilots; the phone reads the synced `DayPlan` and adopts
  the live session through `onRemoteLiveSession` as it does now.
- **Sleeping Mac.** `Timer`s don't fire while asleep. On wake, replan from now
  rather than "catching up" blocks. `restoreGrace` in `AppState` already
  solves the same problem for a single session.
- **The screen-unlock notification** may not reach a sandboxed app. Treat it as
  a bonus; the input-gap rule must work without it.
- **Overlay vs. fullscreen apps and Stage Manager.** Test with a fullscreen
  Xcode/Zoom window and multiple displays before trusting it.
- **Notification fatigue.** Posture prompts, break warnings, block transitions
  and meeting warnings can all collide at a block boundary. Route them through
  one queue that shows one banner at a time and merges ("Stand up and start
  Focus").
- **Short sessions vanish.** `recordSession` drops anything ≤ 120s and
  `pruneShortSessions` sweeps them on launch. Pilot events must live in their
  own log.
- **Synced vs. per-machine.** Templates and learned parameters should sync; the
  autopilot level and break strictness arguably shouldn't (same reasoning as
  `PreferencesStore`'s doc comment).
- **Don't rebuild the old editor.** If users find themselves dragging planned
  blocks around to keep the plan honest, the replanner is missing a trigger.
  Fix the trigger, not the UI.

---

## More ideas to explore

- **HealthKit workouts (iPhone/Watch):** a finished workout auto-logs a Move
  session and tells the planner "workout done → lunch next". This removes the
  most manual step in the example day.
- **Write the plan to a "Cadence" calendar** (EventKit, already full access), so
  focus blocks are visible to colleagues and in other calendar apps, and
  schedulers see you as busy.
- **Shutdown ritual:** the wrap-up block ends with a one-box "how was today?"
  prompt, which is the richest single input to the weekly review.
- **Energy-aware placement:** combine sleep duration (SleepStore) with
  focus-quality-by-hour, so a short night schedules deep work later and
  shorter.
- **Protect the anchors:** when someone books a meeting over the workout, the
  morning brief flags it and offers the nearest free slot, or drafts a decline.
- **Weekend template:** the same machinery with a different template and
  autopilot at "Suggest".

## Open questions

1. How aggressive should autopilot default to: auto-start with undo, or suggest?
2. How strict should breaks be: browser-only, overlay with skip, or overlay with
   no skip?
3. Is the iPhone part of autopilot, or a viewer of the Mac's day?
4. Are calendar titles and reflections OK to send to a cloud model, or
   on-device only?
5. Which "flexible" choices feel natural on a row: ±15m / ±30m / ±1h, or
   words like "morning" and "around lunchtime"?
**Answered (2026-09-29):** the same Mac goes to the office, so office days get
the full Mac autopilot (input detection, overlays). Appointments are in the
calendar, so Out spans can come from event classification rather than being
entered by hand.
