import SwiftUI
import WidgetKit

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

/// Five rows is what a small widget holds — measured, not guessed: rows are
/// 15pt on a 7pt rhythm and the header leaves 119. The medium sizes have no
/// more height, only more width, so the cap is the same and what it buys is
/// room for the name and the streak rather than more habits.
private let habitsThatFit = 5

// MARK: - H1 · Today's habits

/// `DayView`'s habit rows: icon in the habit's colour, name, tick box tinted
/// to match, streak chip closing. Each box is a real button — the whole point
/// of a habit widget is ticking the thing without opening the app.
struct HabitsTodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HabitsToday", intent: SelectHabitsIntent.self,
                               provider: HabitConfigurationProvider()) { entry in
            HabitsTodayView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Habits Today")
        .description("Today's habits, with their streaks. Tap to tick one off.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct HabitsTodayView: View {
    let entry: CadenceEntry

    var body: some View {
        if let snapshot = entry.snapshot, !snapshot.habits.isEmpty {
            let habits = entry.habits(limit: habitsThatFit)
            let column = streakWidth(for: habits)
            VStack(alignment: .leading, spacing: 10) {
                // The count is the day's real score, over every habit — not
                // the score of the few on screen. Reporting 2/5 when there are
                // eight would be a quiet lie.
                WidgetHeader(title: "Habits",
                             trailing: "\(snapshot.habitsKeptToday)/\(snapshot.habits.count)")
                VStack(spacing: 7) {
                    ForEach(habits) { habit in
                        HabitRowView(habit: habit, dateKey: snapshot.todayKey,
                                     streakColumn: column)
                    }
                }
                if snapshot.habits.count > habits.count {
                    Text("\(snapshot.habits.count - habits.count) more in Lantern")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
            }
        } else {
            WidgetEmptyState(message: "Add a habit in Lantern")
        }
    }
}

// MARK: - B2 / H6 · The habit week

/// `PeriodCard`'s habit section, at two sizes. Small gives up the streak chip
/// and some of the name to fit seven cells; medium has room for everything.
struct HabitWeekWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HabitWeek", intent: SelectHabitsIntent.self,
                               provider: HabitConfigurationProvider()) { entry in
            HabitWeekView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Habit Week")
        .description("Each habit's week, in its own colour.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct HabitWeekView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: CadenceEntry
    /// Which family to draw for. Normally the environment's, but
    /// `widgetFamily` is read-only there, so the render tests — which put both
    /// variants on disk — pass it in instead.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var isWide: Bool { family != .systemSmall }

    var body: some View {
        if let snapshot = entry.snapshot, !snapshot.habits.isEmpty {
            let habits = entry.habits(limit: habitsThatFit)
            let column = streakWidth(for: habits)
            VStack(alignment: .leading, spacing: isWide ? 7 : 6) {
                WidgetHeader(title: isWide ? weekLabel(snapshot) : "Habits",
                             trailing: "\(keptThisWeek(snapshot, habits))/\(possible(snapshot, habits))")
                weekdayHeader(snapshot, column: column)
                VStack(spacing: isWide ? 6 : 7) {
                    ForEach(habits) { habit in
                        row(habit, snapshot: snapshot, column: column)
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            WidgetEmptyState(message: "Add a habit in Lantern")
        }
    }

    /// The weekday letters, laid out in the same structure as the cells they
    /// name — by construction rather than by eye, which is the only way they
    /// stay over their own columns.
    private func weekdayHeader(_ snapshot: WidgetSnapshot, column: CGFloat) -> some View {
        HStack(spacing: 0) {
            if isWide {
                Color.clear.frame(width: 118, height: 1)
            } else {
                Spacer(minLength: 0)
            }
            HStack(spacing: isWide ? 0 : 2.5) {
                ForEach(snapshot.weekKeys, id: \.self) { key in
                    Text(letter(key))
                        .font(.system(size: isWide ? 9.5 : 8))
                        .foregroundStyle(key == snapshot.todayKey
                                         ? Theme.textPrimary : Theme.textTertiary)
                        .frame(width: isWide ? nil : 8)
                        .frame(maxWidth: isWide ? .infinity : nil)
                }
            }
            if isWide {
                Color.clear.frame(width: column + 8, height: 1)
            }
        }
    }

    private func row(_ habit: HabitBrief, snapshot: WidgetSnapshot, column: CGFloat) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: isWide ? 7 : 4) {
                TypeIcon(symbol: habit.icon, size: isWide ? 12 : 11)
                    .foregroundStyle(habit.color)
                Text(habit.name)
                    .font(.system(size: isWide ? 11.5 : 10))
                    .foregroundStyle(isWide ? Theme.textSecondary : Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !isWide { Spacer(minLength: 4) }
            }
            .frame(width: isWide ? 118 : nil, alignment: .leading)
            if !isWide { Spacer(minLength: 5) }

            HabitWeekCells(habit: habit, snapshot: snapshot,
                           cell: isWide ? 15 : 8, spacing: isWide ? 3 : 2.5,
                           spread: isWide)

            // The streak chip is what gives way on a small card: icon + name +
            // seven cells + streak wants about 170pt and there are 142.
            if isWide {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    StreakChip(streak: habit.streak, color: habit.color, width: column)
                }
                .frame(width: column + 8)
            }
        }
    }

    private func keptThisWeek(_ snapshot: WidgetSnapshot, _ habits: [HabitBrief]) -> Int {
        habits.reduce(0) { $0 + $1.week(in: snapshot).filter { $0 == true }.count }
    }

    private func possible(_ snapshot: WidgetSnapshot, _ habits: [HabitBrief]) -> Int {
        habits.count * snapshot.weekKeys.filter { !snapshot.isFuture($0) }.count
    }

    private func letter(_ key: String) -> String {
        guard let date = DayKey.date(for: key) else { return "" }
        return String(Calendar.current.veryShortWeekdaySymbols[
            Calendar.current.component(.weekday, from: date) - 1].prefix(1))
    }

    private func weekLabel(_ snapshot: WidgetSnapshot) -> String {
        guard let start = DayKey.date(for: snapshot.weekStartKey),
              let end = Calendar.current.date(byAdding: .day, value: 6, to: start)
        else { return "Habits" }
        let calendar = Calendar.current
        let startLabel = start.formatted(.dateTime.month(.abbreviated).day())
        if calendar.component(.month, from: start) == calendar.component(.month, from: end) {
            return "\(startLabel)-\(calendar.component(.day, from: end))"
        }
        return "\(startLabel)-\(end.formatted(.dateTime.month(.abbreviated).day()))"
    }
}

// MARK: - H8 · The habit trail

/// The habit week without the week: a rolling run of days ending today, with
/// the streak closing each row. No header, no day letters and no names — the
/// rightmost cell is always today and the icon says which habit — so the room
/// they took goes to more days instead.
struct HabitTrailWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HabitTrail", intent: SelectHabitsIntent.self,
                               provider: HabitConfigurationProvider()) { entry in
            HabitTrailView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Habit Trail")
        .description("Each habit's recent days up to today, with its streak.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct HabitTrailView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: CadenceEntry
    /// See `HabitWeekView.familyOverride`.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var isWide: Bool { family != .systemSmall }

    /// How many days back the trail runs, today included. Cells are squeezed
    /// across rather than shrunk, and these are about as many as fit before a
    /// cell stops reading as a day of its own: two weeks on small, four on
    /// medium, which is all of `HabitBrief.trail`.
    private var dayCount: Int { isWide ? HabitBrief.trailLength : 14 }
    /// The gap between days in a row.
    private var gap: CGFloat { isWide ? 3 : 2.5 }
    /// The gap between habits: a little wider than between days, so each
    /// habit reads as its own band.
    private var rowGap: CGFloat { isWide ? 5 : 4.5 }
    /// Cells and streak chip alike, so the row is one band rather than bars
    /// with a badge beside them.
    private let rowHeight: CGFloat = 17
    /// One more than the other habit widgets hold. With no header, six take
    /// 17 × 6 + 4.5 × 5 = 124.5 of a small card's 142; a seventh would need
    /// the rows cut to about 14.
    private let habitLimit = 6

    var body: some View {
        if let snapshot = entry.snapshot, !snapshot.habits.isEmpty {
            let habits = entry.habits(limit: habitLimit)
            let column = streakWidth(for: habits)
            VStack(spacing: rowGap) {
                ForEach(habits) { habit in
                    row(habit, column: column)
                        .frame(height: rowHeight)
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            WidgetEmptyState(message: "Add a habit in Lantern")
        }
    }

    private func row(_ habit: HabitBrief, column: CGFloat) -> some View {
        HStack(spacing: isWide ? 8 : 6) {
            TypeIcon(symbol: habit.icon, size: 12)
                .foregroundStyle(habit.color)
                .frame(width: 14)

            HStack(spacing: gap) {
                ForEach(Array(habit.trail.suffix(dayCount).enumerated()), id: \.offset) { _, kept in
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(kept ? habit.color : Theme.widgetCellEmpty)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            StreakChip(streak: habit.streak, color: habit.color, width: column,
                       height: rowHeight)
        }
    }
}
