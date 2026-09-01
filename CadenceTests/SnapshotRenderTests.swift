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
            // have moods, feelings and a note to lay out.
            dayStats.sessionLog[0].reflection = SessionReflection(
                mood: .meh, feelings: ["Tired", "Frustrated", "Angry"],
                health: ["Headache", "Hungry"],
                notes: "Adding some thoughts about this session. Here are my thoughts"
            )
            dayStats.sessionLog[2].reflection = SessionReflection(
                mood: .great, feelings: ["Motivated", "Energized"]
            )
            // A meal, so the lists show one alongside the sessions.
            dayStats.sessionLog.append(SessionEntry.note(
                reflection: SessionReflection(
                    notes: "Second lunch. Sat heavy.",
                    food: FoodLog(
                        meal: "Lunch",
                        ingredients: ["Chickpeas", "Broccoli", "Rice", "Olive Oil"],
                        before: ["Hungry", "Headache"],
                        after: ["Tired"]
                    )
                ),
                at: todayStart.addingTimeInterval(Double(offset) * 86400 + 12.75 * 3600)
            ))
            // A standalone entry, so the lists show one filed among sessions.
            dayStats.sessionLog.append(SessionEntry.note(
                reflection: SessionReflection(
                    mood: .low, feelings: ["Stuck"],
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
            habit.icon = Theme.pickerIcons[index % Theme.pickerIcons.count]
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

        return AppState(statsStore: stats, habitStore: habits, sleepStore: sleep,
                        sessionTypeStore: SessionTypeStore(persisted: false))
    }

    /// The idle reminder standing in for the Day view's idle row, at a width
    /// too narrow for its buttons to share the row and at one wide enough.
    func testRenderIdleNudge() {
        let state = seededState()
        state.showIdleNudge()
        render(RootView(state: state), name: "1b-day-idle-nudge")
        render(RootView(state: state), name: "1c-day-idle-nudge-wide",
               canvas: CGSize(width: 900, height: 720))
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
            SessionReflectionForm(
                tint: Theme.typeGold,
                mood: .constant(.meh),
                feelings: .constant(["Tired", "Frustrated"]),
                health: .constant(["Headache", "Hungry"]),
                notes: .constant("")
            ),
            name: "7b-reflection-form"
        )
        let newEntry = PendingReflection(
            entryId: UUID(), typeId: "",
            startDate: end, endDate: end,
            initialReflection: nil, source: .newEntry, isNote: true
        )
        render(SessionReflectionSheet(state: state, pending: newEntry), name: "7d-new-entry")

        let foodEntry = PendingReflection(
            entryId: UUID(), typeId: "",
            startDate: end, endDate: end,
            initialReflection: nil, source: .newEntry, isNote: true, kind: .food
        )
        render(SessionReflectionSheet(state: state, pending: foodEntry), name: "7e-food-entry")
        // Again, the questions themselves: the sheet's ScrollView renders blank.
        render(
            FoodEntryForm(
                tint: Theme.typeGold,
                showsTime: true,
                time: .constant(end),
                meal: .constant("Lunch"),
                ingredients: .constant(["Chickpeas", "Broccoli", "Rice"]),
                before: .constant(["Hungry"]),
                after: .constant(["Tired"]),
                notes: .constant("")
            ),
            name: "7f-food-form",
            canvas: CGSize(width: 480, height: 1500)
        )
    }

    func testRenderAllModes() {
        let state = seededState()

        state.mode = .day
        render(RootView(state: state), name: "1-day")
        // iPhone width — where the columns have to share.
        render(RootView(state: state), name: "1g-day-phone",
               canvas: CGSize(width: 393, height: 852))

        state.mode = .week
        render(RootView(state: state), name: "2-week")
        render(RootView(state: state), name: "2a-week-phone",
               canvas: CGSize(width: 393, height: 852))

        state.mode = .habit
        render(RootView(state: state), name: "3-habit")

        state.mode = .day
        state.activePanel = .newSession
        render(RootView(state: state), name: "5-new-session")
        state.activePanel = .sleepEntry
        render(RootView(state: state), name: "4-sleep-entry")
        state.activePanel = .habitEntry
        render(RootView(state: state), name: "5c-habit-entry")
        state.activePanel = .settings
        render(RootView(state: state), name: "6-settings")
        state.activePanel = nil

        // ScrollView contents don't render under ImageRenderer, so the page
        // and sheet bodies (extracted views) are rendered directly too.
        let today = Calendar.current.startOfDay(for: Date())
        func dayCard(pageWidth: CGFloat) -> some View {
            let key = DayRows.key(for: today)
            return VStack(alignment: .leading, spacing: 0) {
                DaySummaryHeader(
                    date: today,
                    header: DaySummary.header(state: state, dayKey: key,
                                              stats: state.statsStore.today,
                                              isToday: true, now: Date()),
                    pageWidth: pageWidth
                )
                DaySummaryCard(state: state, dayKey: key,
                               stats: state.statsStore.today, isToday: true, isExpanded: true,
                               pageWidth: pageWidth)
            }
            .padding(.vertical, 20)
        }
        render(dayCard(pageWidth: size.width), name: "1f-day-card",
               canvas: CGSize(width: 480, height: 1300))
        render(dayCard(pageWidth: 393), name: "1h-day-card-phone",
               canvas: CGSize(width: 393, height: 1300))
        // Wide: the grids stretch to fill the space after the fixed columns.
        render(dayCard(pageWidth: 1000), name: "1i-day-card-wide",
               canvas: CGSize(width: 1000, height: 1200))

        // The day list: past days collapsed, today open at the bottom.
        let rows = Array(DayRows.rows(from: nil, minimumDays: 8).suffix(4))
        render(DayList(state: state, rows: rows, pageWidth: size.width, stickyHeaders: false),
               name: "2b-day-list", canvas: CGSize(width: 480, height: 1700))
        // A past day opened onto its entries.
        if rows.count >= 2 { state.toggleSummaryDay(rows[rows.count - 2].key) }
        render(DayList(state: state, rows: Array(rows.dropLast().suffix(2)), pageWidth: size.width,
                       stickyHeaders: false),
               name: "2c-day-list-past-open", canvas: CGSize(width: 480, height: 1500))
        if rows.count >= 2 { state.toggleSummaryDay(rows[rows.count - 2].key) }

        // The week cards: a finished week and the one in progress, with its
        // "complete Sunday" note.
        let weekRows = Array(WeekRows.rows(from: nil, minimumWeeks: 3).suffix(2))
        // Tall canvases: a stacked (single-column) card is much taller than a
        // paired one, and a canvas it overflows compresses the text rather
        // than spilling — the titles render a size small.
        render(WeekList(state: state, rows: weekRows, pageWidth: size.width, stickyHeaders: false),
               name: "2d-week-list", canvas: CGSize(width: 480, height: 2000))
        render(WeekList(state: state, rows: weekRows, pageWidth: 393, stickyHeaders: false),
               name: "2e-week-list-phone", canvas: CGSize(width: 393, height: 2000))
        render(WeekList(state: state, rows: weekRows, pageWidth: 1000, stickyHeaders: false),
               name: "2f-week-list-wide", canvas: CGSize(width: 1000, height: 1500))

        let habitRows = Array(DayRows.rows(from: nil, minimumDays: 25).suffix(24))
        let rowHeight = DayGridLayout.matchingCell(pageWidth: size.width)
        let habits = state.habitStore.enabledHabits
        let habitCellWidth = HabitLayout.cellWidth(available: size.width - 40, habitCount: habits.count, maxCell: rowHeight)
        render(
            VStack(spacing: 0) {
                HabitHeaderRow(habits: habits, cellWidth: habitCellWidth)
                HabitStreakRow(store: state.habitStore, habits: habits, cellWidth: habitCellWidth)
                    .padding(.bottom, 8)
                HabitDayList(store: state.habitStore, rows: habitRows, habits: habits, cellWidth: habitCellWidth)
            },
            name: "3b-habit-list"
        )

        render(NewSessionSheet(state: state).sections.padding(24), name: "5b-new-session-sections")
        render(HabitChecklist(state: state, date: Date()).padding(24), name: "5d-habit-checklist",
               canvas: CGSize(width: 480, height: 400))
        render(SleepEntryContent(state: state, date: Date(), availableWidth: size.width - 48).padding(24),
               name: "4b-sleep-entry-content", canvas: CGSize(width: 480, height: 420))
        render(SettingsContent(state: state), name: "6b-settings-content")
    }
}
