import SwiftUI
import XCTest
@testable import Cadence

/// Regression: live-resizing the window while the Summary page is scrolled
/// (pinned day headers engaged) crashed the lazy layout. Hosts the real view
/// in a real resizable window and shakes it.
@MainActor
final class SummaryResizeTests: XCTestCase {

    private func seededState() -> AppState {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())

        func entry(_ typeId: String, dayOffset: Int, startHour: Double, minutes: Double) -> SessionEntry {
            let start = todayStart.addingTimeInterval(Double(dayOffset) * 86400 + startHour * 3600)
            return SessionEntry(id: UUID(), category: typeId, durationSeconds: minutes * 60,
                                startDate: start, endDate: start.addingTimeInterval(minutes * 60))
        }

        let stats = StatsStore(persisted: false)
        var days: [DailyStats] = []
        for offset in stride(from: -20, through: 0, by: 1) {
            let day = todayStart.addingTimeInterval(Double(offset) * 86400)
            var dayStats = DailyStats(date: DayRows.key(for: day))
            dayStats.sessionLog = [
                entry("focus", dayOffset: offset, startHour: 9, minutes: 120),
                entry("break", dayOffset: offset, startHour: 13, minutes: 30),
            ]
            dayStats.sessionLog[0].reflection = SessionReflection(
                mood: .meh, feelings: ["Tired"], notes: "A note that wraps at narrow widths, "
                    + "so section heights change as the window resizes."
            )
            days.append(dayStats)
        }
        stats.seed(days: days)

        let habits = HabitStore(persisted: false)
        for name in ["Steps", "Read", "Stretch"] { habits.add(name: name) }

        let sleep = SleepStore(persisted: false)
        for offset in stride(from: -20, through: 0, by: 1) {
            let day = todayStart.addingTimeInterval(Double(offset) * 86400)
            sleep.setEntry(SleepEntry(dateKey: DayRows.key(for: day), bedMinutes: -150, wakeMinutes: 420))
        }

        return AppState(statsStore: stats, habitStore: habits, sleepStore: sleep,
                        sessionTypeStore: SessionTypeStore(persisted: false))
    }

    private func pump(_ seconds: TimeInterval = 0.05) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func findScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for sub in view.subviews {
            if let found = findScrollView(in: sub) { return found }
        }
        return nil
    }

    func testSummarySurvivesResizeWhileScrolled() {
        let state = seededState()
        state.mode = .day
        // Several days open, so section heights differ and change with width.
        let rows = DayRows.rows(from: nil, minimumDays: 8)
        for row in rows.suffix(4) { state.toggleSummaryDay(row.key) }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 940),
            styleMask: [.titled, .resizable],
            backing: .buffered, defer: false
        )
        window.contentView = NSHostingView(rootView: RootView(state: state))
        window.orderFrontRegardless()
        pump(0.3)

        let scrollView = findScrollView(in: window.contentView!)
        XCTAssertNotNil(scrollView, "Summary should host a scroll view")

        // Sweep the width in small continuous steps, as a live resize does,
        // stopping at several scroll positions so pinned headers engage. Long
        // enough that the page's periodic TimelineView ticks land mid-resize.
        var width: CGFloat = 480
        var step: CGFloat = 6
        for index in 0..<700 {
            width += step
            if width > 1200 { step = -7 }
            if width < 430 { step = 5 }
            if index.isMultiple(of: 20), let scrollView, let doc = scrollView.documentView {
                let maxY = max(0, doc.frame.height - scrollView.contentSize.height)
                let fraction = [0.95, 0.5, 0.15, 0.75][(index / 20) % 4]
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: maxY * fraction))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
            window.setContentSize(NSSize(width: width, height: 940))
            window.contentView?.layoutSubtreeIfNeeded()
            pump(0.05)
        }
        pump(0.2)

        window.orderOut(nil)
    }
}
