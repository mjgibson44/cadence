#if DEBUG
import EventKit
import Foundation
#if os(macOS)
import AppKit
#endif

/// A made-up life for App Store screenshots: two months of sessions, habits,
/// sleep and notes, today's day under way with a focus session running, and
/// a few meetings on a calendar that doesn't exist.
///
/// Launched with `-LanternDemo`, Debug builds only. Everything is in memory
/// and the run counts as isolated (`SyncService.isRunningTests`), so nothing
/// reaches iCloud, the real settings, the calendar or the widgets — the
/// demo can run beside the real app on the same Mac without touching it.
enum ScreenshotDemo {
    static let isActive = ProcessInfo.processInfo.arguments.contains("-LanternDemo")

    /// `-LanternDemoPage <name>`: the page to open on — home, day, habit,
    /// sleep, notes, summary, settings, planner, add or session.
    static var page: String? { argument("-LanternDemoPage") }

    /// `-LanternDemoWindow 1440x900`: the Mac window's size, in points.
    static var windowSize: CGSize? {
        guard let parts = argument("-LanternDemoWindow")?.split(separator: "x"), parts.count == 2,
              let width = Double(parts[0]), let height = Double(parts[1]) else { return nil }
        return CGSize(width: width, height: height)
    }

    private static func argument(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// `-LanternDemoLocked`: as a new customer sees it, with the days before
    /// the free fortnight waiting behind the unlock — for the purchase's
    /// review screenshot.
    static var isLocked: Bool { ProcessInfo.processInfo.arguments.contains("-LanternDemoLocked") }

    /// `-LanternDemoMoved`: the plan has just moved something, and says so.
    static var showsMove: Bool { ProcessInfo.processInfo.arguments.contains("-LanternDemoMoved") }

    /// Opens the page asked for on the command line.
    static func open(_ state: AppState) {
        if isLocked {
            HistoryWindow.sellsUnlock = true
            state.unlockStore.previewsAsNewCustomer = true
        }
        if showsMove {
            let today = Calendar.current.startOfDay(for: Date())
            state.showDemoPlanChange(PlanChange(
                anchorId: "workout", name: "Workout",
                from: today.addingTimeInterval(11.25 * 3600), to: today.addingTimeInterval(16 * 3600),
                reason: "because “Design review” was added"))
        }
        switch page {
        case "day": state.showTab(.day)
        case "habit", "sleep", "notes", "summary":
            let mode = AppMode(rawValue: page!)!
            #if os(iOS)
            state.tab = .home
            state.tabPaths[.home] = [.page(mode)]
            #else
            state.mode = mode
            #endif
        case "week": state.zoom = .week
        case "month": state.zoom = .month
        case "settings": state.openUtility(.settings)
        case "planner": state.activePanel = .morning
        case "add": state.isAddMenuOpen = true
        case "session": state.activePanel = .activeSession
        default: break
        }
    }

    #if os(macOS)
    /// Sizes the window and puts it in the screen's top-left corner, once
    /// it's up.
    static func sizeWindow() {
        guard let size = windowSize else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) }),
                  let screen = window.screen ?? NSScreen.main else { return }
            let top = screen.visibleFrame.maxY
            window.setFrame(NSRect(x: screen.visibleFrame.minX + 40, y: top - size.height - 40,
                                   width: size.width, height: size.height), display: true)
        }
    }
    #endif

    static func makeState(now: Date = Date()) -> AppState {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let nowHour = now.timeIntervalSince(today) / 3600
        let history = 62

        // Same numbers every launch, so a retake matches the last one.
        var seed: UInt64 = 0x1A47E5
        func roll() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(1 << 31)
        }

        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

        // MARK: Sessions and notes

        let stats = StatsStore(persisted: false)
        var days: [DailyStats] = []
        for offset in stride(from: -history, through: 0, by: 1) {
            let date = day(offset)
            let weekday = calendar.component(.weekday, from: date)
            // Today is always a working day, so a set taken at the weekend isn't sparse.
            let weekend = offset < 0 && (weekday == 1 || weekday == 7)
            var log: [SessionEntry] = []
            func add(_ typeId: String, _ hour: Double, _ minutes: Double, note: String? = nil) {
                // Today only shows what has already happened.
                guard offset < 0 || hour + minutes / 60 <= nowHour - 0.35 else { return }
                let start = date.addingTimeInterval(hour * 3600)
                var entry = SessionEntry(id: UUID(), category: typeId, durationSeconds: minutes * 60,
                                         startDate: start, endDate: start.addingTimeInterval(minutes * 60))
                if let note { entry.reflection = SessionReflection(notes: note, savedAt: entry.endDate) }
                log.append(entry)
            }
            let jitter = { (roll() - 0.5) * 0.3 }
            if weekend {
                if roll() > 0.3 { add("move", 9 + jitter(), 50 + roll() * 30) }
                if roll() > 0.5 { add("focus", 10.5, 60 + roll() * 30) }
                add("eat", 12.5 + jitter(), 45)
            } else {
                add("move", 7.25 + jitter(), 25 + roll() * 15)
                add("focus", 8.75, 80 + roll() * 15,
                    note: roll() > 0.8 ? "Deep work on the onboarding flow. Cleared the hard part early." : nil)
                add("break", 10.4, 10)
                add("meeting", 10.75, 30)
                add("focus", 11.3, 60 + roll() * 15)
                add("eat", 12.5 + jitter(), 40 + roll() * 15)
                add("move", 13.4, 15, note: roll() > 0.85 ? "Walk around the park. Came back with a clear head." : nil)
                add("focus", 13.75, 75 + roll() * 20)
                add("break", 15.25, 10)
                if roll() > 0.4 { add("meeting", 15.5, 45) }
                add("focus", 16.3, 50 + roll() * 20)
            }
            if offset == 0 {
                log.append(.note(reflection: SessionReflection(
                    notes: "Slept well. Starting with the release checklist while it's quiet."),
                    at: date.addingTimeInterval(min(nowHour - 0.3, 7.9) * 3600)))
            } else if offset == -1 {
                log.append(.note(reflection: SessionReflection(
                    notes: "Good rhythm today. The afternoon walk made the last block easy."),
                    at: date.addingTimeInterval(17.5 * 3600)))
            } else if offset == -3 {
                log.append(.note(reflection: SessionReflection(
                    notes: "Lunch outside with the team. Back at 1:30 and straight into focus."),
                    at: date.addingTimeInterval(13.3 * 3600)))
            } else if offset == -6 {
                log.append(.note(reflection: SessionReflection(
                    notes: "Ten minutes of stretching between calls helped my back a lot."),
                    at: date.addingTimeInterval(15.6 * 3600)))
            }
            var stat = DailyStats(date: DayRows.key(for: date), sessionLog: log)
            let focus = log.filter { $0.category == "focus" }.reduce(0) { $0 + $1.durationSeconds }
            stat.totalFocusSeconds = focus
            stat.totalStandingSeconds = focus * (0.3 + roll() * 0.15)
            days.append(stat)
        }
        stats.seed(days: days)

        // MARK: Habits

        let habits = HabitStore(persisted: false)
        let wanted: [(name: String, icon: String, color: NamedColor, rate: Double)] = [
            ("Walk", "IconFootprints", .green, 0.8),
            ("Read", "IconBook", .blue, 0.7),
            ("Stretch", "IconMove", .orange, 0.62),
            ("Drink water", "IconGlassWater", .cyan, 0.92),
            ("Journal", "IconNotebook", .purple, 0.55),
            ("Guitar", "IconGuitar", .pink, 0.45),
        ]
        for (index, item) in wanted.enumerated() {
            let id = habits.add(name: item.name)
            var habit = habits.habits.first { $0.id == id }!
            habit.icon = item.icon
            habit.colorName = item.color
            habit.sortOrder = index
            habits.update(habit)
            for offset in stride(from: -history, through: 0, by: 1) {
                // Today: the morning ones are done, the rest are still to do.
                // Each has a run going into today, so the streaks have
                // something to say.
                let run = [14, 6, 9, 23, 3, 5][index]
                let kept = offset == 0 ? index == 0 || index == 3
                    : offset >= -run ? true
                    : offset == -run - 1 ? false
                    : roll() < item.rate
                habits.setCompleted(kept, habitId: id, on: DayRows.key(for: day(offset)))
            }
        }

        // MARK: Sleep

        let sleep = SleepStore(persisted: false)
        for offset in stride(from: -history, through: 0, by: 1) {
            let weekend = [1, 7].contains(calendar.component(.weekday, from: day(offset)))
            let bed = -80 + Int(roll() * 55) + (weekend ? 30 : 0)
            let wake = 390 + Int(roll() * 50) + (weekend ? 45 : 0)
            sleep.setEntry(SleepEntry(dateKey: DayRows.key(for: day(offset)),
                                      bedMinutes: bed, wakeMinutes: wake))
        }

        // MARK: Settings and today

        let preferences = PreferencesStore(persisted: false)
        preferences.hasCompletedOnboarding = true
        preferences.runsDayHere = true
        preferences.startsDayHere = false

        let state = AppState(statsStore: stats, habitStore: habits, sleepStore: sleep,
                             sessionTypeStore: SessionTypeStore(persisted: false),
                             preferences: preferences,
                             unlockStore: UnlockStore(usesCloud: false, build: .local))

        let store = EKEventStore()
        func meeting(_ title: String, _ hour: Double, _ minutes: Double) -> ClassifiedEvent {
            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = today.addingTimeInterval(hour * 3600)
            event.endDate = event.startDate.addingTimeInterval(minutes * 60)
            return ClassifiedEvent(event: event, kind: .meeting)
        }
        state.calendarService.useDemoEvents([
            meeting("Design review", 10.75, 30),
            meeting("1:1 with Sam", 14, 30),
            meeting("Planning", 15, 45),
        ])

        let started = today.addingTimeInterval(min(8.5, max(0, nowHour - 1)) * 3600)
        state.dayContextStore.markStarted(.home, isUnusual: false, at: started, for: DayRows.key(for: now))
        state.refreshPlan(now: now)
        state.selectedTypeId = "focus"
        state.selectPreset(50)
        state.startSession(asksAboutOutgoing: false,
                           startingAt: now.addingTimeInterval(-18 * 60))
        // Starting the session replans the day around it, and depending on
        // the hour that can bump an anchor and say so. Not in a screenshot,
        // unless one's asked for (`-LanternDemoMoved`).
        state.dismissPlanChange()
        // Whatever the hour leaves no room for — lunch, by the afternoon —
        // goes as "Not today" would put it, rather than as a warning.
        let squeezed = state.todayPlan?.notes.map(\.id) ?? []
        if !squeezed.isEmpty {
            state.dayContextStore.dropAnchors(squeezed, for: DayRows.key(for: now))
            state.refreshPlan(now: now)
            state.dismissPlanChange()
        }
        open(state)
        return state
    }
}
#endif
