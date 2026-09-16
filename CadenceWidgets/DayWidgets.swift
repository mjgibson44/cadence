import SwiftUI
import WidgetKit

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

// MARK: - A1 · Today's column

/// The Day page's hour column, whole. There is no session row under it: the
/// grid takes the height instead, which is what buys it the app's own fine
/// grain — twelve five-minute cells an hour rather than four.
struct TodayColumnWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayColumn", provider: CadenceProvider()) { entry in
            TodayColumnView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Today's Column")
        .description("The whole day as the Day page draws it, hour by hour.")
        .supportedFamilies([.systemSmall])
    }
}

struct TodayColumnView: View {
    let entry: CadenceEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            let painter = DayPainter(snapshot: snapshot, key: snapshot.todayKey, now: entry.date)
            VStack(alignment: .leading, spacing: 9) {
                WidgetHeader(title: entry.date.formatted(.dateTime.weekday(.abbreviated).day()),
                             trailing: TimeFormatting.shortDuration(
                                Double(snapshot.today?.totalMinutes ?? 0) * 60))
                HourColumn(painter: painter, cellsPerHour: 12)
            }
        } else {
            WidgetEmptyState()
        }
    }
}

// MARK: - A4 · Day ribbon

/// The day on one track, with the figure it adds up to leading. No header —
/// the figure says what this is, and the ribbon gets the room back.
struct DayRibbonWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayRibbon", provider: CadenceProvider()) { entry in
            DayRibbonView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Day Ribbon")
        .description("Today's total, over the shape of the day it came from.")
        .supportedFamilies([.systemSmall])
    }
}

struct DayRibbonView: View {
    let entry: CadenceEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            let painter = DayPainter(snapshot: snapshot, key: snapshot.todayKey, now: entry.date)
            VStack(alignment: .leading, spacing: 0) {
                Text(TimeFormatting.shortDuration(Double(focusMinutes(snapshot)) * 60))
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(subtitle(snapshot))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .padding(.top, 4)
                Spacer(minLength: 8)
                DayRibbon(painter: painter, height: 36)
                DayAxis().padding(.top, 6)
            }
        } else {
            WidgetEmptyState()
        }
    }

    /// The headline is focus time, which is what the day is usually being
    /// measured by — meetings get named underneath rather than folded in.
    private func focusMinutes(_ snapshot: WidgetSnapshot) -> Int {
        let focusIds = snapshot.types.filter { $0.dailyGoalMinutes > 0 || $0.id == "focus" }.map(\.id)
        let primary = focusIds.contains("focus") ? "focus" : (focusIds.first ?? "focus")
        return snapshot.minutesToday(primary)
    }

    private func subtitle(_ snapshot: WidgetSnapshot) -> String {
        let meeting = snapshot.minutesToday("meeting")
        guard meeting > 0 else { return "focus" }
        return "focus · \(TimeFormatting.shortDuration(Double(meeting) * 60)) meetings"
    }
}
