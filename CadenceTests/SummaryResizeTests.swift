import SwiftUI
import XCTest
@testable import Cadence

/// Regression: live-resizing the window while the Day page is scrolled
/// crashed the lazy layout. Hosts the real view in a real resizable window
/// and shakes it — the width sweep also crosses the grid's grain switch, so
/// the columns are rebuilt mid-resize on the way through.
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
                notes: "Meh. Tired. A note that wraps at narrow widths, "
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

    /// The Summary page sums a stretch's sessions, habits and nights onto one
    /// card and graphs them. Hosts it for real and scrolls it: work that
    /// heavy hangs or crashes here rather than in the user's hands.
    func testAllTimePageHostsAndScrolls() {
        let state = seededState()
        state.mode = .summary

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 900),
            styleMask: [.titled, .resizable],
            backing: .buffered, defer: false
        )
        window.contentView = NSHostingView(rootView: RootView(state: state))
        window.orderFrontRegardless()
        pump(0.4)

        let scrollView = findScrollView(in: window.contentView!)
        XCTAssertNotNil(scrollView, "The Summary page should host a scroll view")
        for fraction in [0.0, 0.25, 0.5, 0.85, 1.0] {
            guard let scrollView, let doc = scrollView.documentView else { break }
            let maxY = max(0, doc.frame.height - scrollView.contentSize.height)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: maxY * fraction))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            pump(0.15)
        }
        window.orderOut(nil)
    }

    func testSummarySurvivesResizeWhileScrolled() {
        let state = seededState()
        state.mode = .day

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
