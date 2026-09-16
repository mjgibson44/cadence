import SwiftUI

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

/// What one day looks like, cell by cell.
///
/// The ribbon, the block row and the hour column are three shapes of the same
/// question — "what was happening at this minute?" — so they ask it here
/// rather than each deciding for itself and slowly disagreeing.
struct DayPainter {
    let snapshot: WidgetSnapshot
    let key: String
    let now: Date

    var day: DayBrief? { snapshot.day(key) }
    var isToday: Bool { key == snapshot.todayKey }
    /// A day the app hasn't reached. Drawn emptier rather than left out, so
    /// every card keeps the same shape all week.
    var isFuture: Bool { snapshot.isFuture(key) }

    var nowMinute: Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// The running session, if it belongs to this day.
    private var active: ActiveBrief? {
        guard isToday, let active = snapshot.active else { return nil }
        return active
    }

    var activeColor: Color? {
        active.flatMap { snapshot.type($0.typeId)?.color }
    }

    /// How far the running session has actually got: from its start to now.
    var livedActive: MinuteSpan? {
        guard let active else { return nil }
        let start = minute(of: active.startDate)
        return start < nowMinute ? MinuteSpan(start: max(0, start), end: nowMinute) : nil
    }

    /// What it still plans to cover. Drawn in the type's colour but dimmed —
    /// it hasn't happened, and the grid shouldn't claim it has.
    var plannedActive: MinuteSpan? {
        guard let active, !active.isOvertime(at: now) else { return nil }
        let end = min(24 * 60, minute(of: active.targetEndDate))
        return end > nowMinute ? MinuteSpan(start: nowMinute, end: end) : nil
    }

    /// How a cell covering `minute` should be filled, or nil for an empty one.
    /// Ordered by authority: what happened, then what is happening, then what
    /// is planned, then the night, and finally whether the day got here at all.
    func fill(at minute: Int) -> (color: Color, opacity: Double)? {
        if let span = day?.spans.first(where: { $0.span.start <= minute && minute < $0.span.end }),
           let color = snapshot.type(span.typeId)?.color {
            return (color, 1)
        }
        if let lived = livedActive, lived.start <= minute, minute < lived.end,
           let color = activeColor {
            return (color, 1)
        }
        if let planned = plannedActive, planned.start <= minute, minute < planned.end,
           let color = activeColor {
            return (color, 0.32)
        }
        if day?.sleep.contains(where: { $0.start <= minute && minute < $0.end }) == true {
            return (Theme.nightDim, 1)
        }
        return nil
    }

    /// The background a cell with nothing in it takes: a step darker once the
    /// day hasn't been lived, so "nothing logged" and "not yet" don't read the
    /// same.
    func emptyFill(at minute: Int) -> Color {
        (isFuture || (isToday && minute >= nowMinute)) ? Theme.widgetCellFuture : Theme.widgetCellEmpty
    }

    private func minute(of date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
