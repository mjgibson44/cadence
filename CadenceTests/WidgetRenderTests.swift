import SwiftUI
import WidgetKit
import XCTest
@testable import Cadence

/// Renders every widget at its real point size to
/// `$TMPDIR/cadence-widgets/*.png`, so a design can be looked at without
/// building the extension, installing it and adding it to a home screen.
///
/// Sizes are iPhone 6.7" points, which is what the mockups were drawn at.
@MainActor
final class WidgetRenderTests: XCTestCase {

    private enum Family {
        static let small = CGSize(width: 170, height: 170)
        static let medium = CGSize(width: 364, height: 170)
        static let large = CGSize(width: 364, height: 382)
    }

    private var directory: URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("cadence-widgets", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func render<Content: View>(_ view: Content, _ name: String, size: CGSize) {
        let renderer = ImageRenderer(content:
            view
                .padding(14)
                .frame(width: size.width, height: size.height)
                // Not our own background: iOS lays a material over
                // `containerBackground`, and what a card actually sits on was
                // measured off a device at #292929 down to #1A1A19. Rendering
                // on that is the only way to tell here whether an empty cell
                // will be visible there.
                .background(
                    LinearGradient(colors: [Color(hex: 0x292929), Color(hex: 0x1A1A19)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .environment(\.colorScheme, .dark)
        )
        renderer.scale = 3
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:])
        else { return XCTFail("Could not render \(name)") }
        try? png.write(to: directory.appendingPathComponent("\(name).png"))
        print("WIDGET-DIR \(directory.path)")
        // The directory is inside the app's sandbox container, so each render
        // rides along in the result bundle too, for
        // `xcresulttool export attachments`.
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: - A plausible Wednesday afternoon

    /// The same data the mockups were drawn against: mid-way through a
    /// 50-minute Focus session on Wednesday 16 September, 2:11pm.
    private func seeded(locked: Bool = false) -> (WidgetSnapshot, Date) {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())
        let now = todayStart.addingTimeInterval(14 * 3600 + 11 * 60)

        func entry(_ typeId: String, _ dayOffset: Int, _ from: Double, _ to: Double) -> SessionEntry {
            let day = todayStart.addingTimeInterval(Double(dayOffset) * 86400)
            let start = day.addingTimeInterval(from * 3600)
            let end = day.addingTimeInterval(to * 3600)
            return SessionEntry(id: UUID(), category: typeId,
                                durationSeconds: end.timeIntervalSince(start),
                                startDate: start, endDate: end)
        }

        let stats = StatsStore(persisted: false)
        var days: [DailyStats] = []
        // Four weeks of plausible days, as far back as Home's cards look;
        // today stops at 1:45pm because the session running now hasn't been
        // logged yet.
        for offset in stride(from: -27, through: 0, by: 1) {
            let day = todayStart.addingTimeInterval(Double(offset) * 86400)
            let weekday = calendar.component(.weekday, from: day)
            var stat = DailyStats(date: DayRows.key(for: day))
            if weekday == 1 || weekday == 7 {
                stat.sessionLog = [entry("needs", offset, 8.6, 9.3),
                                   entry("move", offset, 10, 11),
                                   entry("media", offset, 19, 21)]
            } else {
                stat.sessionLog = [
                    entry("needs", offset, 7.16, 7.66),
                    entry("focus", offset, 8, 8.83),
                    entry("break", offset, 8.83, 9),
                    entry("meeting", offset, 9, 9.5),
                    entry("focus", offset, 9.58, 10.41),
                    entry("move", offset, 10.41, 10.66),
                    entry("focus", offset, 10.66, 11.5),
                    entry("meeting", offset, 11.5, 12),
                    entry("needs", offset, 12.08, 12.58),
                    entry("focus", offset, 12.66, 13.5),
                    entry("break", offset, 13.5, 13.75),
                ]
                if offset < 0 {
                    stat.sessionLog += [entry("focus", offset, 14, 15.5),
                                        entry("media", offset, 19.5, 20.5)]
                }
            }
            days.append(stat)
        }
        stats.seed(days: days)

        let sleep = SleepStore(persisted: false)
        // Nights that vary, with one missed, so the bars have a shape.
        for offset in stride(from: -27, through: 0, by: 1) where offset != -9 {
            let day = todayStart.addingTimeInterval(Double(offset) * 86400)
            let wobble = [0, 35, -40, 20, -75, 50, 10][(-offset) % 7]
            sleep.setEntry(SleepEntry(dateKey: DayRows.key(for: day),
                                      bedMinutes: -55 - wobble / 2, wakeMinutes: 405 + wobble))
        }

        let habits = HabitStore(persisted: false)
        let specs: [(String, String, NamedColor, Int)] = [
            ("Brush teeth", "face.smiling", .green, 13),
            ("Water", "drop", .cyan, 14),
            ("Movement", "bolt.fill", .red, 13),
            ("Sleep 8 hours", "moon", .indigo, 3),
            ("Meditate", "heart", .pink, 0),
            ("Read", "book", .yellow, 6),
        ]
        for (index, spec) in specs.enumerated() {
            let id = habits.add(name: spec.0)
            if var habit = habits.habits.first(where: { $0.id == id }) {
                habit.icon = spec.1
                habit.colorName = spec.2
                habit.sortOrder = index
                habits.update(habit)
            }
            // Counted back from yesterday for the ones today hasn't renewed —
            // the grace-day case the widgets have to get right.
            let skipsToday = [0, 2, 4].contains(index)
            for back in 0..<spec.3 {
                let offset = skipsToday ? -(back + 1) : -back
                let day = todayStart.addingTimeInterval(Double(offset) * 86400)
                habits.setCompleted(true, habitId: id, on: DayRows.key(for: day))
            }
        }

        let types = SessionTypeStore(persisted: false)
        let start = todayStart.addingTimeInterval(13.75 * 3600)
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 50 * 60,
                              startDate: start, targetEndDate: start.addingTimeInterval(50 * 60))

        let snapshot = WidgetBridge.snapshot(
            statsStore: stats, habitStore: habits, sleepStore: sleep, sessionTypeStore: types,
            active: session,
            suggestion: SessionSuggestion(
                config: types.config(for: "move")!, minutes: 15,
                reason: "It’s been 47 min since your last break"),
            lockedBefore: locked ? HistoryWindow.start(today: now) : nil,
            now: now)
        return (snapshot, now)
    }

    // MARK: - Locked

    /// The medium Home-card widgets for someone past their free fortnight
    /// who hasn't unlocked: the locked days aren't in the snapshot at all,
    /// and a panel says so where they'd be drawn.
    func testRenderLockedWidgets() {
        let (snapshot, now) = seeded(locked: true)
        XCTAssertEqual(snapshot.lockedCount(lastDays: WidgetSnapshot.windowLength), 14)
        XCTAssertEqual(snapshot.lockedCount(lastDays: WidgetSnapshot.windowLength / 2), 0)
        // Nothing from before the fortnight was written out.
        XCTAssertTrue(snapshot.nights.prefix(14).allSatisfy { $0 == nil })
        XCTAssertTrue(snapshot.dayTotals.prefix(14).allSatisfy(\.isEmpty))
        XCTAssertTrue(snapshot.habits.allSatisfy { !$0.trail.prefix(14).contains(true) })
        // The Summary widget adds up the open fortnight alone.
        XCTAssertEqual(snapshot.allTime.dayCount, 14)

        let entry = CadenceEntry(date: now, snapshot: snapshot)
        render(HabitTrailView(entry: entry, familyOverride: .systemMedium), "locked-habits-medium",
               size: Family.medium)
        render(SleepCardView(entry: entry, familyOverride: .systemMedium), "locked-sleep-medium",
               size: Family.medium)
        render(SessionsCardView(entry: entry, familyOverride: .systemMedium), "locked-sessions-medium",
               size: Family.medium)
        render(SummaryCardView(entry: entry, familyOverride: .systemMedium), "locked-summary-medium",
               size: Family.medium)
        // The small ones show the fortnight alone, and so nothing's locked.
        render(HabitTrailView(entry: entry, familyOverride: .systemSmall), "locked-habits-small",
               size: Family.small)
    }

    // MARK: - Every family

    func testRenderEveryWidget() {
        let (snapshot, now) = seeded()
        let entry = CadenceEntry(date: now, snapshot: snapshot)

        render(TodayColumnView(entry: entry), "A1-today-column", size: Family.small)
        render(DayRibbonView(entry: entry), "A4-day-ribbon", size: Family.small)
        render(WeekView(entry: entry, familyOverride: .systemSmall), "B1-week-small",
               size: Family.small)
        render(HabitWeekView(entry: entry, familyOverride: .systemSmall), "B2-habit-week-small",
               size: Family.small)
        for (family, size, suffix) in [(WidgetFamily.systemSmall, Family.small, "small"),
                                       (.systemMedium, Family.medium, "medium")] {
            render(HabitTrailView(entry: entry, familyOverride: family), "home-habits-\(suffix)", size: size)
            render(SleepCardView(entry: entry, familyOverride: family), "home-sleep-\(suffix)", size: size)
            render(SessionsCardView(entry: entry, familyOverride: family), "home-sessions-\(suffix)",
                   size: size)
            render(SummaryCardView(entry: entry, familyOverride: family), "home-summary-\(suffix)",
                   size: size)
        }
        render(HabitsTodayView(entry: entry), "H1-habits-today", size: Family.small)

        render(WeekView(entry: entry, familyOverride: .systemMedium), "C1-week-medium",
               size: Family.medium)
        render(HabitWeekView(entry: entry, familyOverride: .systemMedium), "H6-habit-week-medium",
               size: Family.medium)
        render(TodayView(entry: entry), "H7-today", size: Family.medium)

        render(WeekCardView(entry: entry), "D1-week-card", size: Family.large)

        // Nothing published yet: a fresh install, or one never opened since
        // the widget was added. Every widget has to say something here.
        render(TodayView(entry: CadenceEntry(date: now, snapshot: nil)), "empty-state",
               size: Family.medium)
    }

    /// Cheap guards on the seeded data, so a render that looks wrong can be
    /// told apart from data that was wrong before it got drawn.
    func testTheSeededDayIsWhatTheRendersClaim() {
        let (snapshot, _) = seeded()
        XCTAssertEqual(snapshot.habits.count, 6)
        XCTAssertEqual(snapshot.habitsKeptToday, 3, "three of the six are still open at 2pm")
        XCTAssertNotNil(snapshot.active)
        XCTAssertEqual(snapshot.weekKeys.count, 7)
        XCTAssertFalse(snapshot.days.isEmpty)
        // The run a widget must not report as broken just because it is 2pm.
        let brushTeeth = snapshot.habits.first { $0.name == "Brush teeth" }
        XCTAssertEqual(brushTeeth?.streak, 13)
        XCTAssertTrue(brushTeeth?.isAtRisk ?? false)
    }
}
