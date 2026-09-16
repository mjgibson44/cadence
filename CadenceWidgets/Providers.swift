import SwiftUI
import WidgetKit

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

/// One moment in a widget's timeline. The snapshot is the same across every
/// entry — only `date` moves, which is what lets the grid creep forward
/// without the app having to publish anything.
struct CadenceEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    /// Which habits the user picked, if they did. Empty means "the first few".
    var selectedHabitIds: [String] = []

    /// The habits this entry should draw, capped to what the family can hold.
    func habits(limit: Int) -> [HabitBrief] {
        guard let snapshot else { return [] }
        let chosen = selectedHabitIds.isEmpty
            ? snapshot.habits
            : selectedHabitIds.compactMap { id in snapshot.habits.first { $0.id == id } }
        return Array(chosen.prefix(limit))
    }
}

/// What every provider here does, which is the same thing.
enum CadenceTimeline {

    /// The snapshot as the widget should see it: what the app published, plus
    /// any ticks made here that the app hasn't absorbed yet.
    static func current() -> WidgetSnapshot? {
        WidgetSnapshot.load().map { $0.applying(WidgetCommandQueue.pending()) }
    }

    /// Half-hourly to the end of the day.
    ///
    /// WidgetKit allows a widget a few dozen refreshes a day — nowhere near
    /// enough to tick a clock, which is why every clock here is rendered from
    /// an instant instead. What genuinely needs new entries is the day grid
    /// creeping forward and the now-line moving, and half an hour is fine
    /// grain for that. The app's own `reloadAllTimelines()` on every edit does
    /// the real work; this is the floor for a day the app isn't opened.
    static func entries(snapshot: WidgetSnapshot?, habitIds: [String] = [],
                        now: Date = Date()) -> Timeline<CadenceEntry> {
        let calendar = Calendar.current
        let endOfDay = calendar.date(byAdding: .day, value: 1,
                                     to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(3600)
        var entries: [CadenceEntry] = []
        var date = now
        while date < endOfDay && entries.count < 24 {
            entries.append(CadenceEntry(date: date, snapshot: snapshot, selectedHabitIds: habitIds))
            date = date.addingTimeInterval(30 * 60)
        }
        if entries.isEmpty {
            entries = [CadenceEntry(date: now, snapshot: snapshot, selectedHabitIds: habitIds)]
        }
        // Reload once the last entry is spent — which, at the end of a day, is
        // also when everything on screen needs to roll over anyway.
        return Timeline(entries: entries, policy: .atEnd)
    }
}

/// For the widgets that need no configuration.
struct CadenceProvider: TimelineProvider {
    func placeholder(in context: Context) -> CadenceEntry {
        CadenceEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (CadenceEntry) -> Void) {
        completion(CadenceEntry(date: Date(), snapshot: CadenceTimeline.current()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CadenceEntry>) -> Void) {
        completion(CadenceTimeline.entries(snapshot: CadenceTimeline.current()))
    }
}

/// For the habit widgets, which carry a picker.
struct HabitConfigurationProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CadenceEntry {
        CadenceEntry(date: Date(), snapshot: nil)
    }

    func snapshot(for configuration: SelectHabitsIntent, in context: Context) async -> CadenceEntry {
        CadenceEntry(date: Date(), snapshot: CadenceTimeline.current(),
                     selectedHabitIds: ids(from: configuration))
    }

    func timeline(for configuration: SelectHabitsIntent, in context: Context) async -> Timeline<CadenceEntry> {
        CadenceTimeline.entries(snapshot: CadenceTimeline.current(),
                                habitIds: ids(from: configuration))
    }

    private func ids(from configuration: SelectHabitsIntent) -> [String] {
        (configuration.habits ?? []).map(\.id)
    }
}
