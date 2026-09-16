import SwiftUI
import WidgetKit

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

/// H7 · Habits + session.
///
/// The whole day on one card: the habits down the left with their tick boxes,
/// the day's shape and the running session down the right. The only widget
/// here that doesn't make you choose which half of the app you care about
/// today — which is why it's the one to add first.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Today", intent: SelectHabitsIntent.self,
                               provider: HabitConfigurationProvider()) { entry in
            TodayView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Today")
        .description("Habits and the running session, side by side.")
        .supportedFamilies([.systemMedium])
    }
}

struct TodayView: View {
    let entry: CadenceEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            let habits = entry.habits(limit: 5)
            let column = streakWidth(for: habits)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 9) {
                    WidgetHeader(title: "Habits",
                                 trailing: "\(snapshot.habitsKeptToday)/\(snapshot.habits.count)")
                    VStack(spacing: 7) {
                        ForEach(habits) { habit in
                            HabitRowView(habit: habit, dateKey: snapshot.todayKey,
                                         streakColumn: column, nameSize: 11)
                        }
                    }
                    Spacer(minLength: 0)
                }

                Rectangle().fill(Theme.divider).frame(width: 1)

                sessionColumn(snapshot)
                    .frame(width: 140)
            }
        } else {
            WidgetEmptyState()
        }
    }

    private func sessionColumn(_ snapshot: WidgetSnapshot) -> some View {
        let painter = DayPainter(snapshot: snapshot, key: snapshot.todayKey, now: entry.date)
        return VStack(alignment: .leading, spacing: 0) {
            // Aligned with the habit rows rather than the header above them:
            // the ribbon is the day, not a title for it.
            DayRibbon(painter: painter, height: 14).padding(.top, 20)
            Spacer(minLength: 8)

            if let active = snapshot.active, let type = snapshot.type(active.typeId) {
                ActiveSessionLine(active: active, type: type)
                    .padding(.bottom, 8)
                ActiveProgress(active: active, type: type, height: 12, now: entry.date)
                Text(active.isOvertime(at: entry.date)
                     ? "over by \(TimeFormatting.shortDuration(entry.date.timeIntervalSince(active.targetEndDate)))"
                     : "until \(active.targetEndDate.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))")
                    .font(.system(size: 11))
                    .foregroundStyle(active.isOvertime(at: entry.date)
                                     ? Theme.statusWarn : Theme.textSecondary)
                    .lineLimit(1)
                    .padding(.top, 7)
            } else if let suggestion = snapshot.suggestion,
                      let type = snapshot.type(suggestion.typeId) {
                // Nothing running: what the app would suggest starting, in
                // the words it already writes about why.
                HStack(spacing: 7) {
                    TypeChip(type: type, size: 20)
                    Text(type.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(suggestion.minutes)m")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
                if let reason = suggestion.reason {
                    Text(reason)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2)
                        .padding(.top, 6)
                }
            } else {
                Text("No session running")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}
