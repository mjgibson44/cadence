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
                // Different rhythm per habit so streaks and gaps both appear.
                let done = (offset - index) % (index + 2) != 0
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
        render(
            SessionSummaryList(
                entries: state.statsStore.today.sessionLog,
                typeStore: state.sessionTypeStore
            )
            .padding(20),
            name: "7c-session-list"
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
        // iPhone width. The idle row carries two buttons plus its title, and
        // this is the width where they have to share.
        render(RootView(state: state), name: "1g-day-phone",
               canvas: CGSize(width: 393, height: 852))

        let originalDayDisplayMode = state.dayDisplayMode
        state.dayDisplayMode = .hybrid
        render(RootView(state: state), name: "1f-day-hybrid-wide",
               canvas: CGSize(width: 900, height: 940))
        state.dayDisplayMode = originalDayDisplayMode

        state.mode = .summary
        render(RootView(state: state), name: "2-week")

        state.mode = .habit
        render(RootView(state: state), name: "3-habit")

        state.mode = .sleep
        render(RootView(state: state), name: "4-sleep")

        state.mode = .day
        state.activePanel = .newSession
        render(RootView(state: state), name: "5-new-session")

        // The panel's chips and footer follow the selected type's color.
        state.selectedTypeId = "break"
        render(RootView(state: state), name: "5b-new-session-break")
        state.selectedTypeId = "focus"

        state.activePanel = .settings
        render(RootView(state: state), name: "6-settings")
        state.activePanel = nil

        // ScrollView contents don't render under ImageRenderer, so the list
        // bodies (extracted views) are rendered directly too.
        let rows = Array(DayRows.rows(from: nil, minimumDays: 25).suffix(24))
        // Shared row height keeps Week / Habit / Sleep row heights consistent
        // with the Day grid.
        let rowHeight = DayGridLayout.matchingCell(pageWidth: size.width)
        // The setting decides whether days start open. It is persisted, and
        // the test host *is* the app — so whatever the user had set has to go
        // back exactly as it was.
        let showSessions = state.summaryShowSessions
        defer { state.summaryShowSessions = showSessions }
        // Days shut: two bar rows apiece.
        state.summaryShowSessions = false
        render(WeekList(state: state, rows: rows, barHeight: rowHeight), name: "2b-week-list")
        // Days open, each with its sessions underneath.
        state.summaryShowSessions = true
        render(WeekList(state: state, rows: Array(rows.suffix(3)), barHeight: rowHeight),
               name: "2c-week-list-sessions")
        let habits = state.habitStore.enabledHabits
        let habitCellWidth = HabitLayout.cellWidth(available: size.width - 40, habitCount: habits.count, maxCell: rowHeight)
        render(
            VStack(spacing: 0) {
                HabitHeaderRow(habits: habits, cellWidth: habitCellWidth)
                HabitStreakRow(store: state.habitStore, habits: habits, cellWidth: habitCellWidth)
                    .padding(.bottom, 8)
                HabitDayList(store: state.habitStore, rows: rows, habits: habits, cellWidth: habitCellWidth)
            },
            name: "3b-habit-list"
        )
        let sleepMetrics = SleepLayout.metrics(available: size.width - 40)
        render(
            VStack(spacing: 12) {
                SleepWindowsHeader(cellWidth: sleepMetrics.cellWidth, cellGap: sleepMetrics.cellGap)
                    .padding(.horizontal, 20)
                SleepDayList(store: state.sleepStore, rows: rows, cellWidth: sleepMetrics.cellWidth,
                             cellGap: sleepMetrics.cellGap, cellHeight: rowHeight)
            },
            name: "4b-sleep-list"
        )
        render(SettingsContent(state: state), name: "6b-settings-content")
    }
}
