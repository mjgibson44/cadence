import SwiftUI
import XCTest
@testable import Cadence

/// Renders each mode to /tmp/cadence-snapshots/*.png for visual review.
/// Uses in-memory stores seeded with demo data — never touches real data.
@MainActor
final class SnapshotRenderTests: XCTestCase {

    private let size = CGSize(width: 480, height: 940)

    private func render<Content: View>(_ view: Content, name: String, canvas: CGSize? = nil) {
        let canvas = canvas ?? size
        let renderer = ImageRenderer(content: view
            .frame(width: canvas.width, height: canvas.height)
            .background(Theme.background)
            .environment(\.colorScheme, .dark)
        )
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Could not render \(name)")
            return
        }
        // The test host is sandboxed, so a literal /tmp path is redirected
        // into its container and silently unwritable — take the temp
        // directory the sandbox actually gives us and print where it landed.
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("cadence-snapshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
        print("SNAPSHOT-DIR \(dir.path)")
        // The container itself can't be read from outside the app, so each
        // render rides along in the result bundle too, for
        // `xcresulttool export attachments`.
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func seededState() -> AppState {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())

        func entry(_ typeId: String, dayOffset: Int, startHour: Double, minutes: Double) -> SessionEntry {
            let start = todayStart.addingTimeInterval(Double(dayOffset) * 86400 + startHour * 3600)
            return SessionEntry(id: UUID(), category: typeId, durationSeconds: minutes * 60,
                                startDate: start, endDate: start.addingTimeInterval(minutes * 60))
        }

        // ~25 days of session history with a month boundary in range.
        let stats = StatsStore(persisted: false)
        var days: [DailyStats] = []
        for offset in stride(from: -24, through: 0, by: 1) {
            let day = todayStart.addingTimeInterval(Double(offset) * 86400)
            var dayStats = DailyStats(date: DayRows.key(for: day))
            dayStats.sessionLog = [
                entry("focus", dayOffset: offset, startHour: 9, minutes: Double(120 + (offset % 3) * 45)),
                entry("meeting", dayOffset: offset, startHour: 11.5, minutes: 60),
                entry("break", dayOffset: offset, startHour: 13, minutes: 30),
                entry("move", dayOffset: offset, startHour: 8, minutes: 25),
                entry("needs", dayOffset: offset, startHour: 8.5, minutes: 20),
                entry("media", dayOffset: offset, startHour: 20, minutes: 45),
            ]
            // A couple of reflected sessions per day, so the summary lists
            // have something written to lay out.
            dayStats.sessionLog[0].reflection = SessionReflection(
                notes: "Meh. Tired. Frustrated. Angry. Headache. Hungry. "
                    + "Adding some thoughts about this session. Here are my thoughts"
            )
            dayStats.sessionLog[2].reflection = SessionReflection(
                notes: "Great. Motivated. Energized"
            )
            // Two standalone entries, so the lists show them filed among the
            // sessions.
            dayStats.sessionLog.append(SessionEntry.note(
                reflection: SessionReflection(
                    notes: "Lunch. Chickpeas. Broccoli. Rice. Olive Oil. Sat heavy."
                ),
                at: todayStart.addingTimeInterval(Double(offset) * 86400 + 12.75 * 3600)
            ))
            dayStats.sessionLog.append(SessionEntry.note(
                reflection: SessionReflection(
                    notes: "Stuck on the sync bug. Writing it down to stop circling it."
                ),
                at: todayStart.addingTimeInterval(Double(offset) * 86400 + 10.5 * 3600)
            ))
            days.append(dayStats)
        }
        stats.seed(days: days)

        let habits = HabitStore(persisted: false)
        for name in ["Steps", "Read", "Stretch", "Water", "Journal", "No Sugar"] {
            habits.add(name: name)
        }
        for (index, var habit) in habits.habits.enumerated() {
            habit.colorName = Theme.pickerColors[index % Theme.pickerColors.count]
            habit.icon = IconCatalog.all[(index * 7) % IconCatalog.all.count].asset
            habits.update(habit)
        }
        for (index, habit) in habits.habits.enumerated() {
            for offset in stride(from: -24, through: 0, by: 1) {
                let day = todayStart.addingTimeInterval(Double(offset) * 86400)
                // Different rhythm per habit so streaks and gaps both appear;
                // the first is kept every day, so the Week cards have a super
                // habit to show.
                let done = index == 0 || (offset - index) % (index + 2) != 0
                habits.setCompleted(done, habitId: habit.id, on: DayRows.key(for: day))
            }
        }

        let sleep = SleepStore(persisted: false)
        for offset in stride(from: -24, through: 0, by: 1) {
            let day = todayStart.addingTimeInterval(Double(offset) * 86400)
            sleep.setEntry(SleepEntry(
                dateKey: DayRows.key(for: day),
                bedMinutes: -150 + (offset % 4) * 30,
                wakeMinutes: 390 + (abs(offset) % 5) * 30
            ))
        }

        // Onboarding is over as far as the snapshots are concerned — it is
        // rendered on purpose by its own test, not on top of every other one.
        let preferences = PreferencesStore(persisted: false)
        preferences.hasCompletedOnboarding = true

        return AppState(statsStore: stats, habitStore: habits, sleepStore: sleep,
                        sessionTypeStore: SessionTypeStore(persisted: false),
                        preferences: preferences)
    }

    /// Each settings tab on its own, at the Mac's settings measure, to check
    /// the spacing between groups and what hides when a switch is off.
    func testRenderSettingsTabs() {
        let state = seededState()
        state.preferences.autopilotLevel = .off
        for tab in SettingsTab.available {
            render(SettingsContent(state: state, tab: tab).frame(maxHeight: .infinity, alignment: .top),
                   name: "6d-settings-\(tab.rawValue)", canvas: CGSize(width: 720, height: 1800))
        }
        // The switches off, so everything that hangs on them goes.
        state.preferences.suggestionsEnabled = false
        state.preferences.breakBlocksWorkSites = false
        state.idleNudgesEnabled = false
        render(SettingsContent(state: state, tab: .focus).frame(maxHeight: .infinity, alignment: .top),
               name: "6d-settings-focus-off", canvas: CGSize(width: 720, height: 1800))
        render(SettingsContent(state: state, tab: .sessions).frame(maxHeight: .infinity, alignment: .top),
               name: "6d-settings-sessions-off", canvas: CGSize(width: 720, height: 1800))
    }

    /// The unlock, as a customer with more than a fortnight behind them meets
    /// it: a day from two months ago, and a month's Summary card, each
    /// replaced by the card; then Settings for a new customer, an early
    /// user, and a test build previewing.
    func testRenderUnlock() {
        func lockedState(build: EarlyAccess.Build, preview: Bool = false) -> AppState {
            let state = seededState()
            let unlock = UnlockStore(defaults: UserDefaults(suiteName: "unlock-snapshots-\(UUID())")!,
                                     usesCloud: false, build: build,
                                     firstDownload: Date().addingTimeInterval(-90 * 86400))
            unlock.previewsAsNewCustomer = preview
            let locked = AppState(statsStore: state.statsStore, habitStore: state.habitStore,
                                  sleepStore: state.sleepStore, sessionTypeStore: state.sessionTypeStore,
                                  preferences: state.preferences, unlockStore: unlock)
            // A customer since the download, 90 days ago, with history from
            // 75 days back — well past the free fortnight.
            let old = Calendar.current.date(byAdding: .day, value: -75, to: Calendar.current.startOfDay(for: Date()))!
            locked.habitStore.setCompleted(true, habitId: locked.habitStore.habits[0].id,
                                           on: DayRows.key(for: old))
            return locked
        }

        let state = lockedState(build: .appStore)
        let lastMonth = Calendar.current.date(byAdding: .day, value: -40, to: Date())!
        state.selectDay(Calendar.current.date(byAdding: .day, value: -3, to: Date())!)
        // A day still in the window, to compare against.
        XCTAssertFalse(state.isHistoryLocked(from: state.selectedDay))
        XCTAssertTrue(state.isHistoryLocked(from: lastMonth))

        let dayCanvas = CGSize(width: 900, height: 720)
        render(DayColumns(state: state, day: lastMonth, pageWidth: dayCanvas.width,
                          viewportHeight: dayCanvas.height, scrolls: false)
                .historyLock(state.isHistoryLocked(from: lastMonth), state: state),
               name: "8a-unlock-day-mac", canvas: dayCanvas)
        let phone = CGSize(width: 393, height: 760)
        render(DayColumns(state: state, day: lastMonth, pageWidth: phone.width,
                          viewportHeight: phone.height, scrolls: false, tabsOnTop: true)
                .historyLock(true, state: state),
               name: "8b-unlock-day-phone", canvas: phone)

        let month = SummaryRange.month.period(offset: -2)
        XCTAssertTrue(state.isHistoryLocked(from: month.start, through: month.end))
        render(PeriodCard(state: state, kind: .summary(.month), period: month,
                          statsByDay: SummaryView.statsByDay(state), pageWidth: 720, now: Date(),
                          chartPeriod: month)
                .historyLock(true, state: state, alignment: .top)
                .frame(maxHeight: .infinity, alignment: .top),
               name: "8c-unlock-summary-month", canvas: CGSize(width: 720, height: 820))

        // The pages that hold back what's before the fortnight rather than
        // lock whole: Home's cards, the Habits grid and graph, and the
        // Sessions card, each with its strip.
        let lockedBefore = try! XCTUnwrap(state.historyLockedBefore())
        render(HomeCards(state: state, now: Date()).padding(16).frame(maxHeight: .infinity, alignment: .top),
               name: "8i-unlock-home", canvas: CGSize(width: 640, height: 1500))
        let fourWeeks = TrailingRows.row(days: HabitView.dayCount)
        render(VStack(spacing: 20) {
                   UnlockStrip(state: state, lockedBefore: lockedBefore).padding(.horizontal, 16)
                   HabitTrailGrid(state: state, habits: state.habitStore.enabledHabits, days: fourWeeks.days,
                                  lockedBefore: lockedBefore)
                   HabitKeptChart(state: state, habits: state.habitStore.enabledHabits, period: fourWeeks,
                                  now: Date(), lockedBefore: lockedBefore)
                       .padding(.horizontal, 16)
               }
               .padding(.vertical, 16).frame(maxHeight: .infinity, alignment: .top),
               name: "8j-unlock-habits", canvas: CGSize(width: 720, height: 620))
        render(PeriodCard(state: state, kind: .sessions, period: fourWeeks,
                          statsByDay: SummaryView.statsByDay(state), pageWidth: 720, now: Date(),
                          lockedBefore: lockedBefore)
                .frame(maxHeight: .infinity, alignment: .top),
               name: "8k-unlock-sessions", canvas: CGSize(width: 720, height: 1400))

        render(UnlockCard(state: state).padding(20), name: "8d-unlock-card",
               canvas: CGSize(width: 420, height: 440))

        let settingsCanvas = CGSize(width: 720, height: 360)
        render(UnlockSettingsSection(state: state).padding(24).frame(maxHeight: .infinity, alignment: .top),
               name: "8e-unlock-settings-customer", canvas: settingsCanvas)
        render(UnlockSettingsSection(state: lockedState(build: .testFlight)).padding(24)
                .frame(maxHeight: .infinity, alignment: .top),
               name: "8f-unlock-settings-early", canvas: settingsCanvas)
        let preview = lockedState(build: .local, preview: true)
        XCTAssertTrue(preview.isHistoryLocked(from: lastMonth))
        render(UnlockSettingsSection(state: preview).padding(24).frame(maxHeight: .infinity, alignment: .top),
               name: "8g-unlock-settings-preview", canvas: settingsCanvas)
        render(UnlockCard(state: preview).padding(20), name: "8h-unlock-card-preview",
               canvas: CGSize(width: 420, height: 460))
    }

    /// The break's light at points through a breath, growing out of the
    /// dark: nothing at the bottom, an ember, halfway, and full.
    func testRenderBreathingLight() {
        let canvas = CGSize(width: 900, height: 600)
        for level in [0.0, 0.1, 0.5, 1.0] {
            render(BreathingGrid { _ in level },
                   name: "9-breathing-\(Int(level * 100))", canvas: canvas)
        }
    }

    /// The splash's light, small, at the bottom, middle and top of a breath.
    func testRenderSplashLight() {
        for level in [0.0, 0.5, 1.0] {
            render(SplashLight(heldLevel: level).padding(20).background(SplashLight.pageColor),
                   name: "0-splash-light-\(Int(level * 100))", canvas: CGSize(width: 280, height: 280))
        }
    }

    /// The idle reminder standing in for the Day view's idle row, at a width
    /// too narrow for its buttons to share the row and at one wide enough.
    func testRenderIdleNudge() {
        let state = seededState()
        state.showIdleNudge()
        render(RootView(state: state), name: "1b-day-idle-nudge")
        render(RootView(state: state), name: "1c-day-idle-nudge-wide",
               canvas: CGSize(width: 900, height: 720))

        // The idle bar on its own: one line either way, in full words while
        // they fit and shorter ones when they don't.
        let idle = seededState()
        render(ActiveSessionBar(state: idle), name: "1m-idle-bar-wide",
               canvas: CGSize(width: 900, height: 90))
        render(ActiveSessionBar(state: idle), name: "1n-idle-bar-narrow",
               canvas: CGSize(width: 393, height: 90))
    }

    /// The active-session container, with its progress bar on the top row.
    /// Goes through the persisted-session key (the only way in — AppState owns
    /// `activeSession`), and puts back whatever was there afterwards.
    func testRenderActiveSession() {
        let key = "cadence.activeSession"
        let defaults = UserDefaults.standard
        let previous = defaults.data(forKey: key)
        defer {
            if let previous {
                defaults.set(previous, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        let start = Date().addingTimeInterval(-28 * 60)
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 45 * 60,
                             startDate: start, targetEndDate: start.addingTimeInterval(45 * 60))
        defaults.set(try! JSONEncoder().encode(session), forKey: key)

        let state = seededState()
        XCTAssertNotNil(state.activeSession)
        render(RootView(state: state), name: "1d-day-active-session")
        render(RootView(state: state), name: "1e-day-active-session-wide",
               canvas: CGSize(width: 900, height: 720))
        // The same session expanded onto its own page, narrow and wide.
        render(ActiveSessionScreen(state: state), name: "1f-active-session-expanded")
        render(ActiveSessionScreen(state: state), name: "1g-active-session-expanded-wide",
               canvas: CGSize(width: 900, height: 720))
    }

    /// The menu bar popover, both ways round. `MenuBarExtra` in `.window`
    /// style renders a real view, so it can be looked at here rather than only
    /// by clicking the menu bar.
    func testRenderMenuBarPopover() {
        render(MenuBarPopover(state: seededState()), name: "8a-menubar-idle",
               canvas: CGSize(width: 320, height: 230))

        // Same seam the active-session renders use: AppState owns
        // `activeSession`, and the persisted key is the only way in.
        let key = "cadence.activeSession"
        let defaults = UserDefaults.standard
        let previous = defaults.data(forKey: key)
        defer {
            if let previous {
                defaults.set(previous, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        let start = Date().addingTimeInterval(-26 * 60)
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 50 * 60,
                              startDate: start, targetEndDate: start.addingTimeInterval(50 * 60))
        defaults.set(try! JSONEncoder().encode(session), forKey: key)

        let running = seededState()
        XCTAssertNotNil(running.activeSession)
        render(MenuBarPopover(state: running), name: "8b-menubar-running",
               canvas: CGSize(width: 320, height: 300))
    }

    /// The post-session prompt, and the session lists it feeds.
    func testRenderSessionReflection() {
        let state = seededState()
        let end = Calendar.current.date(bySettingHour: 9, minute: 15, second: 0, of: Date())!
        let pending = PendingReflection(
            entryId: UUID(), typeId: "focus",
            startDate: end.addingTimeInterval(-15 * 60), endDate: end,
            initialReflection: nil, source: .completedSession
        )
        render(SessionReflectionSheet(state: state, pending: pending), name: "7-reflection-prompt")
        // The questions live inside a ScrollView, which ImageRenderer leaves
        // blank — so the form is rendered on its own as well.
        render(
            SessionReflectionForm(time: .constant(end), notes: .constant("")),
            name: "7b-reflection-form"
        )
        let newEntry = PendingReflection(
            entryId: UUID(), typeId: "",
            startDate: end, endDate: end,
            initialReflection: nil, source: .newEntry, isNote: true
        )
        render(SessionReflectionSheet(state: state, pending: newEntry), name: "7d-new-entry")
        // Again, the question itself: the sheet's ScrollView renders blank.
        // A fresh entry is the only one that gets to say when it happened.
        render(
            SessionReflectionForm(showsTime: true, time: .constant(end),
                                  notes: .constant("Rice bowl. Sat heavy.")),
            name: "7e-new-entry-form"
        )
    }

    /// The first-run flow: the chrome at the top, then each step's body on
    /// its own — the flow wraps them in a ScrollView, which ImageRenderer
    /// draws blank.
    func testRenderOnboarding() {
        let state = seededState()
        state.preferences.hasCompletedOnboarding = false

        render(OnboardingView(state: state), name: "0-onboarding-welcome")
        render(OnboardingView(state: state), name: "0a-onboarding-welcome-phone",
               canvas: CGSize(width: 393, height: 852))

        for (index, step) in OnboardingView.Step.allCases.enumerated() {
            render(OnboardingStepBody(state: state, step: step).padding(24),
                   name: "0b\(index)-onboarding-\(step.rawValue)",
                   canvas: CGSize(width: 480, height: 1200))
            render(OnboardingStepBody(state: state, step: step).padding(24),
                   name: "0c\(index)-onboarding-\(step.rawValue)-phone",
                   canvas: CGSize(width: 393, height: 1200))
        }

        // Sessions off: the planner greys out, since it plans sessions.
        state.preferences.sessionsEnabled = false
        state.preferences.sleepEnabled = false
        render(OnboardingStepBody(state: state, step: .features).padding(24),
               name: "0d-onboarding-features-sessions-off", canvas: CGSize(width: 480, height: 900))
        render(OnboardingStepBody(state: state, step: .ready).padding(24),
               name: "0d-onboarding-ready-sessions-off", canvas: CGSize(width: 480, height: 900))
        render(HomeCards(state: state, now: Date()).padding(16).background(Theme.background),
               name: "0d-home-sessions-sleep-off", canvas: CGSize(width: 640, height: 1100))
    }

    /// The two panels that replaced system controls: the month grid that
    /// stands in for DatePicker(.graphical), and the icon picker now that
    /// there are a hundred icons to page rather than thirteen.
    func testRenderPickers() {
        render(CadenceDatePicker(selection: Date()) { _ in },
               name: "9-date-picker",
               canvas: CGSize(width: CadenceDatePicker.panelWidth,
                              height: CadenceDatePicker.panelHeight))
        render(IconColorPicker(icon: "IconDumbbell", colorName: .teal) { _, _ in },
               name: "9a-icon-picker",
               canvas: CGSize(width: IconColorPicker.panelWidth,
                              height: IconColorPicker.panelHeight))
    }

    /// Every icon in the catalog at once, so a bad conversion shows up as a
    /// blank or mangled cell rather than only in whichever picker uses it.
    func testRenderIconSheet() {
        let columns = 10
        render(
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 8), count: columns),
                      spacing: 8) {
                ForEach(IconCatalog.all, id: \.asset) { entry in
                    TypeIcon(symbol: entry.asset, size: 20)
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(Theme.chip)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                }
            }
            .padding(20),
            name: "9b-icon-sheet",
            canvas: CGSize(width: CGFloat(columns) * 42 + 40,
                           height: CGFloat((IconCatalog.all.count + columns - 1) / columns) * 42 + 40)
        )
    }

    /// Home as a brand-new install first lands on it, setup finished: no
    /// history, the starter habits, the stock session types.
    func testRenderFirstLaunchHome() {
        let habits = HabitStore(persisted: false)
        habits.seedStarterHabits()
        let preferences = PreferencesStore(persisted: false)
        preferences.hasCompletedOnboarding = true
        preferences.autopilotLevel = .off
        let state = AppState(statsStore: StatsStore(persisted: false), habitStore: habits,
                             sleepStore: SleepStore(persisted: false),
                             sessionTypeStore: SessionTypeStore(persisted: false),
                             preferences: preferences)
        // The cards on their own, since Home's ScrollView renders blank:
        // iPhone width, then the Mac's default.
        render(HomeCards(state: state, now: Date()).padding(16), name: "0f-home-first-launch-phone",
               canvas: CGSize(width: 393, height: 1500))
        render(HomeCards(state: state, now: Date()).padding(16), name: "0g-home-first-launch",
               canvas: CGSize(width: 480, height: 1500))
        state.mode = .home
        render(RootView(state: state), name: "0h-home-first-launch-window")
    }

    func testRenderAllModes() {
        let state = seededState()
        // Rendering the window runs its launch, which on a weekday morning
        // puts the Mac's morning sheet over every page drawn here.
        state.preferences.autopilotLevel = .off

        // Home's cards sit in a ScrollView, which ImageRenderer leaves blank,
        // so they're rendered on their own: the Mac's default width, and a
        // wide window, where they stop growing.
        render(HomeCards(state: state, now: Date()).padding(16), name: "0-home-cards",
               canvas: CGSize(width: 480, height: 1500))
        render(HomeCards(state: state, now: Date()).padding(16).frame(maxWidth: HomePage.maxWidth),
               name: "0a-home-cards-wide", canvas: CGSize(width: 900, height: 1500))
        state.mode = .home
        render(RootView(state: state), name: "0b-home")
        state.mode = .sleep
        render(RootView(state: state), name: "0c-sleep")

        state.mode = .day
        render(RootView(state: state), name: "1-day")
        // iPhone width — where the columns have to share.
        render(RootView(state: state), name: "1g-day-phone",
               canvas: CGSize(width: 393, height: 852))

        state.mode = .sessions
        render(RootView(state: state), name: "2-sessions")
        render(RootView(state: state), name: "2a-sessions-phone",
               canvas: CGSize(width: 393, height: 852))

        state.mode = .summary
        render(RootView(state: state), name: "2k-summary")
        state.mode = .habit
        render(RootView(state: state), name: "3-habit")

        state.mode = .day
        state.activePanel = .newSession
        render(RootView(state: state), name: "5-new-session")
        state.activePanel = .sleepEntry
        render(RootView(state: state), name: "4-sleep-entry")
        state.activePanel = .habitEntry
        render(RootView(state: state), name: "5c-habit-entry")
        state.activePanel = nil
        state.openUtility(.settings)
        render(RootView(state: state), name: "6-settings")
        state.openUtility(.search)
        render(RootView(state: state), name: "8-search")
        state.closeUtility()

        // The search with something typed: the page itself, then its hits on
        // their own — they sit in a ScrollView, which ImageRenderer leaves
        // blank — at a Mac width and a phone width.
        render(SearchSheet(state: state, initialQuery: "tired"), name: "8a-search-typed")
        render(SearchResultsList(state: state, query: "tired").padding(24),
               name: "8b-search-results", canvas: CGSize(width: 480, height: 1200))
        render(SearchResultsList(state: state, query: "sync bug").padding(24),
               name: "8c-search-results-phone", canvas: CGSize(width: 393, height: 900))

        // ScrollView contents don't render under ImageRenderer, so the page
        // and sheet bodies (extracted views) are rendered directly too.
        let today = Calendar.current.startOfDay(for: Date())
        // The Day page's two columns: the quarter-hour grid on a phone, the
        // five-minute grid once the window has room for it, and — on a wide
        // window — the timeline still on the left with the list centred in
        // the room it left.
        render(DayColumns(state: state, day: today, pageWidth: 480,
                          viewportHeight: 900, scrolls: false),
               name: "1f-day-columns", canvas: CGSize(width: 480, height: 900))
        render(DayColumns(state: state, day: today, pageWidth: 393,
                          viewportHeight: 660, scrolls: false),
               name: "1h-day-columns-phone", canvas: CGSize(width: 393, height: 660))
        render(DayColumns(state: state, day: today, pageWidth: 1000,
                          viewportHeight: 900, scrolls: false),
               name: "1i-day-columns-wide", canvas: CGSize(width: 1000, height: 900))
        render(DayColumns(state: state, day: today, pageWidth: 1440,
                          viewportHeight: 900, scrolls: false),
               name: "1i2-day-columns-widest", canvas: CGSize(width: 1440, height: 900))
        // A short window: the rows shrink so all 24 hours still fit.
        render(DayColumns(state: state, day: today, pageWidth: 700,
                          viewportHeight: 420, scrolls: false),
               name: "1k-day-columns-short", canvas: CGSize(width: 700, height: 420))
        // A past day: no meetings ahead of it, and the arrows can step on.
        render(DayColumns(state: state, day: today.addingTimeInterval(-86400), pageWidth: 700,
                          viewportHeight: 900, scrolls: false),
               name: "1j-day-columns-past", canvas: CGSize(width: 700, height: 900))

        // The Sessions card: twenty-eight day rows and the session table,
        // and no habits.
        let sessions = TrailingRows.row(days: 28)
        let statsByDay = state.statsByDay
        // Tall canvases: a stacked (single-column) card is much taller than a
        // paired one, and a canvas it overflows compresses the text rather
        // than spilling — the titles render a size small.
        render(PeriodCard(state: state, kind: .sessions, period: sessions, statsByDay: statsByDay,
                          pageWidth: size.width),
               name: "2d-sessions-card", canvas: CGSize(width: 480, height: 1300))
        render(PeriodCard(state: state, kind: .sessions, period: sessions, statsByDay: statsByDay,
                          pageWidth: 393),
               name: "2e-sessions-card-phone", canvas: CGSize(width: 393, height: 1300))
        render(PeriodCard(state: state, kind: .sessions, period: sessions, statsByDay: statsByDay,
                          pageWidth: 1000),
               name: "2f-sessions-card-wide", canvas: CGSize(width: 1000, height: 1200))

        // The 30d card, which no page opens any more but the kind still
        // draws: the cells close up, and the day rows break into weeks.
        let thirtyDay = TrailingRows.row(days: 30)
        render(PeriodCard(state: state, kind: .thirtyDay, period: thirtyDay, statsByDay: statsByDay,
                          pageWidth: size.width),
               name: "2h-thirty-day-card", canvas: CGSize(width: 480, height: 1500))
        render(PeriodCard(state: state, kind: .thirtyDay, period: thirtyDay, statsByDay: statsByDay,
                          pageWidth: 393),
               name: "2i-thirty-day-card-phone", canvas: CGSize(width: 393, height: 1500))
        render(PeriodCard(state: state, kind: .thirtyDay, period: thirtyDay, statsByDay: statsByDay,
                          pageWidth: 1000),
               name: "2j-thirty-day-card-wide", canvas: CGSize(width: 1000, height: 1400))

        // The Summary card over a year: no day rows, each habit as three
        // figures rather than a row of cells, and the graph a bar a week — or
        // on a phone, a month. Pinned to the top and clipped — a canvas the
        // card overflows centres it, which would render the middle of the
        // card instead of the totals.
        let year = SummaryRange.year.period(offset: 0)
        let yearSoFar = SummaryRange.elapsed(year)
        render(PeriodCard(state: state, kind: .summary(.year), period: yearSoFar, statsByDay: statsByDay,
                          pageWidth: size.width, chartPeriod: year)
                .frame(height: 1400, alignment: .top).clipped(),
               name: "2l-summary-year-card", canvas: CGSize(width: 480, height: 1400))
        render(PeriodCard(state: state, kind: .summary(.year), period: yearSoFar, statsByDay: statsByDay,
                          pageWidth: 1000, chartPeriod: year)
                .frame(height: 1400, alignment: .top).clipped(),
               name: "2m-summary-year-card-wide", canvas: CGSize(width: 1000, height: 1400))
        // The tightest the three habit columns ever get: a phone has to fit
        // them and still leave the habit names something to read in.
        let fortnight = SummaryRange.fourteenDays.period(offset: 0)
        render(PeriodCard(state: state, kind: .summary(.fourteenDays), period: fortnight,
                          statsByDay: statsByDay, pageWidth: 393)
                .frame(height: 1000, alignment: .top).clipped(),
               name: "2n-summary-fortnight-card-phone", canvas: CGSize(width: 393, height: 1000))

        // The habits page's grid: the last four weeks, ending today.
        render(HabitTrailGrid(state: state, habits: state.habitStore.enabledHabits,
                              days: TrailingRows.row(days: HabitView.dayCount).days)
                .padding(.vertical, 16),
               name: "3b-habit-list", canvas: CGSize(width: 480, height: 300))

        render(NewSessionSheet(state: state).sections.padding(24), name: "5b-new-session-sections")
        render(MorningSheet(state: state).content.padding(24), name: "5e-morning",
               canvas: CGSize(width: 480, height: 1100))
        #if os(macOS)
        state.posturePrompt = .stand
        render(PromptPanelView(state: state).padding(20), name: "5f-prompt-panel",
               canvas: CGSize(width: 400, height: 160))
        state.posturePrompt = nil
        #endif
        render(HabitChecklist(state: state, date: Date()).padding(24), name: "5d-habit-checklist",
               canvas: CGSize(width: 480, height: 400))
        let sleepKey = DayRows.key(for: Date())
        render(SleepEntryContent(state: state, date: Date(),
                                 draft: .constant(state.sleepStore.entry(for: sleepKey)
                                     ?? SleepEntry(dateKey: sleepKey, bedMinutes: nil, wakeMinutes: nil)),
                                 availableWidth: size.width - 48).padding(24),
               name: "4b-sleep-entry-content", canvas: CGSize(width: 480, height: 420))
        render(SettingsContent(state: state), name: "6b-settings-content")
        render(SettingsSheet(state: state), name: "6c-settings-tabs", canvas: CGSize(width: 480, height: 200))
        // The list without the card's glass, which ImageRenderer never
        // finishes drawing.
        render(AddMenuList(state: state, metrics: .phone) { _ in }.frame(width: AddMenuCard.width),
               name: "6e-add-menu-phone", canvas: CGSize(width: AddMenuCard.width, height: 300))
        render(AddMenuList(state: state, metrics: .mac) { _ in }.frame(width: 220), name: "6f-add-menu-mac",
               canvas: CGSize(width: 220, height: 280))
        // The session-type table at a phone width: three switch columns and a
        // name field have to share what's left of 393pt.
        render(SettingsContent(state: state).padding(.horizontal, 24),
               name: "6c-settings-content-phone", canvas: CGSize(width: 393, height: 2600))
    }
}
