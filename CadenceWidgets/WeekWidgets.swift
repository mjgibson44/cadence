import SwiftUI
import WidgetKit

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

// MARK: - B1 / C1 · Week ribbons

/// The Week page's day rows, miniaturised. One widget at two sizes: small
/// keeps the header and a weekday letter, medium drops the header — you don't
/// need telling it's this week — and gives the seven days the whole card.
struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Week", provider: CadenceProvider()) { entry in
            WeekView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("This Week")
        .description("Seven days, each as the shape of the day it was.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct WeekView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: CadenceEntry
    /// Which family to draw for. Normally the environment's, but
    /// `widgetFamily` is read-only there, so the render tests — which put both
    /// variants on disk — pass it in instead.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    var body: some View {
        if let snapshot = entry.snapshot {
            if family == .systemMedium {
                // No header: the day labels carry the dates, and "which seven
                // days" is a different question from "is it this week".
                VStack(spacing: 6) {
                    ForEach(snapshot.weekKeys, id: \.self) { key in
                        row(key: key, snapshot: snapshot, wide: true)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    WidgetHeader(title: weekLabel(snapshot),
                                 trailing: TimeFormatting.shortDuration(weekMinutes(snapshot) * 60))
                    VStack(spacing: 6) {
                        ForEach(snapshot.weekKeys, id: \.self) { key in
                            row(key: key, snapshot: snapshot, wide: false)
                        }
                    }
                }
            }
        } else {
            WidgetEmptyState()
        }
    }

    private func row(key: String, snapshot: WidgetSnapshot, wide: Bool) -> some View {
        let painter = DayPainter(snapshot: snapshot, key: key, now: entry.date)
        let isToday = key == snapshot.todayKey
        return HStack(spacing: wide ? 9 : 7) {
            Text(wide ? wideLabel(key) : letter(key))
                .font(.system(size: wide ? 9.5 : 9, weight: isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Theme.textPrimary : Theme.textTertiary)
                .fixedSize()
                .frame(width: wide ? 24 : 7, alignment: .leading)
                .lineLimit(1)
            DayRibbon(painter: painter, height: wide ? 15 : 11)
        }
        .frame(maxHeight: wide ? .infinity : nil)
    }

    private func letter(_ key: String) -> String {
        guard let date = DayKey.date(for: key) else { return "" }
        return String(Calendar.current.veryShortWeekdaySymbols[
            Calendar.current.component(.weekday, from: date) - 1].prefix(1))
    }

    /// "M14" — the letter and the date, since a medium card has no header to
    /// say which week it is.
    private func wideLabel(_ key: String) -> String {
        guard let date = DayKey.date(for: key) else { return "" }
        return letter(key) + "\(Calendar.current.component(.day, from: date))"
    }

    private func weekLabel(_ snapshot: WidgetSnapshot) -> String {
        guard let start = DayKey.date(for: snapshot.weekStartKey),
              let end = Calendar.current.date(byAdding: .day, value: 6, to: start)
        else { return "Week" }
        let calendar = Calendar.current
        let startLabel = start.formatted(.dateTime.month(.abbreviated).day())
        if calendar.component(.month, from: start) == calendar.component(.month, from: end) {
            return "\(startLabel)-\(calendar.component(.day, from: end))"
        }
        return "\(startLabel)-\(end.formatted(.dateTime.month(.abbreviated).day()))"
    }

    private func weekMinutes(_ snapshot: WidgetSnapshot) -> Double {
        Double(snapshot.weekKeys.compactMap { snapshot.day($0)?.totalMinutes }.reduce(0, +))
    }
}

// MARK: - D1 · The Week card

/// The app's summary card trimmed to fit: Overall, the session table with
/// its Total and Daily-avg columns, and the seven days as the app's real
/// fifteen-minute blocks. The only size with room for the grid it is made of.
struct WeekCardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WeekCard", provider: CadenceProvider()) { entry in
            WeekCardView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Week Card")
        .description("The Week page: sleep, habits, what each type came to, and every day.")
        .supportedFamilies([.systemLarge])
    }
}

struct WeekCardView: View {
    let entry: CadenceEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(range(snapshot))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    Text("Week")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(.bottom, 10)

                WidgetHeader(title: "Overall").padding(.bottom, 8)
                VStack(spacing: 6) {
                    statRow("Sleep",
                            total: snapshot.weekSleepNights == 0 ? "—"
                                : TimeFormatting.sleepHours(minutes: snapshot.weekSleepMinutes),
                            average: snapshot.weekSleepNights == 0 ? "—"
                                : TimeFormatting.sleepHours(
                                    minutes: snapshot.weekSleepMinutes / snapshot.weekSleepNights))
                    statRow("Habits",
                            total: "\(habitsKept(snapshot))/\(habitsPossible(snapshot))",
                            average: "\(averageLabel(snapshot))/\(snapshot.habits.count)")
                }

                rule
                WidgetHeader(title: "Sessions").padding(.bottom, 8)
                VStack(spacing: 6) {
                    ForEach(topTypes(snapshot), id: \.type.id) { item in
                        typeRow(item, of: topTypes(snapshot).first?.minutes ?? 1, snapshot: snapshot)
                    }
                }

                rule
                WidgetHeader(title: "Sessions by Day").padding(.bottom, 9)
                VStack(spacing: 4) {
                    ForEach(snapshot.weekKeys, id: \.self) { key in
                        HStack(spacing: 8) {
                            Text(letter(key))
                                .font(.system(size: 9.5,
                                              weight: key == snapshot.todayKey ? .bold : .regular))
                                .foregroundStyle(key == snapshot.todayKey
                                                 ? Theme.textPrimary : Theme.textTertiary)
                                .frame(width: 9)
                            DayBlocks(painter: DayPainter(snapshot: snapshot, key: key,
                                                          now: entry.date))
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            }
        } else {
            WidgetEmptyState()
        }
    }

    private var rule: some View {
        Rectangle().fill(Theme.divider).frame(height: 1).padding(.vertical, 11)
    }

    private func statRow(_ label: String, total: String, average: String) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 8)
            value(total, unit: "Total")
            value(average, unit: "Avg").padding(.leading, 10)
        }
        .lineLimit(1)
    }

    private func value(_ text: String, unit: String) -> some View {
        HStack(spacing: 5) {
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            Text(unit)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    /// The four biggest types. All six plus seven day rows overflows the card,
    /// and the tail of the table is where the least is being said.
    private func topTypes(_ snapshot: WidgetSnapshot) -> [(type: TypeBrief, minutes: Int)] {
        var totals: [String: Int] = [:]
        for key in snapshot.weekKeys {
            for (id, minutes) in snapshot.day(key)?.minutesByType ?? [:] {
                totals[id, default: 0] += minutes
            }
        }
        let known: [(type: TypeBrief, minutes: Int)] = totals.compactMap { id, minutes in
            snapshot.type(id).map { (type: $0, minutes: minutes) }
        }
        let sorted = known.sorted { lhs, rhs in
            lhs.minutes != rhs.minutes ? lhs.minutes > rhs.minutes : lhs.type.id < rhs.type.id
        }
        return Array(sorted.prefix(4))
    }

    private func typeRow(_ item: (type: TypeBrief, minutes: Int), of largest: Int,
                         snapshot: WidgetSnapshot) -> some View {
        HStack(spacing: 8) {
            TypeIcon(symbol: item.type.icon, size: 12)
                .foregroundStyle(item.type.color)
            Text(item.type.name)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 56, alignment: .leading)
                .lineLimit(1)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.chip)
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(item.type.color)
                        .frame(width: geo.size.width * min(1, Double(item.minutes) / Double(max(1, largest))))
                }
            }
            .frame(height: 9)
            Text(TimeFormatting.shortDuration(Double(item.minutes) * 60))
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 54, alignment: .trailing)
                .lineLimit(1)
            Text(TimeFormatting.shortDuration(Double(item.minutes / max(1, elapsedDays(snapshot))) * 60))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 42, alignment: .trailing)
                .lineLimit(1)
        }
    }

    /// Days of the week that have happened — the average's divisor, so a
    /// Wednesday doesn't read as though it were dividing by seven.
    private func elapsedDays(_ snapshot: WidgetSnapshot) -> Int {
        snapshot.weekKeys.filter { !snapshot.isFuture($0) }.count
    }

    private func habitsKept(_ snapshot: WidgetSnapshot) -> Int {
        snapshot.habits.reduce(0) { total, habit in
            total + habit.week(in: snapshot).filter { $0 == true }.count
        }
    }

    private func habitsPossible(_ snapshot: WidgetSnapshot) -> Int {
        snapshot.habits.count * elapsedDays(snapshot)
    }

    private func averageLabel(_ snapshot: WidgetSnapshot) -> String {
        let days = max(1, elapsedDays(snapshot))
        let value = (Double(habitsKept(snapshot)) / Double(days) * 10).rounded() / 10
        return value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)
    }

    private func letter(_ key: String) -> String {
        guard let date = DayKey.date(for: key) else { return "" }
        return String(Calendar.current.veryShortWeekdaySymbols[
            Calendar.current.component(.weekday, from: date) - 1].prefix(1))
    }

    private func range(_ snapshot: WidgetSnapshot) -> String {
        guard let start = DayKey.date(for: snapshot.weekStartKey),
              let end = Calendar.current.date(byAdding: .day, value: 6, to: start)
        else { return "Week" }
        let calendar = Calendar.current
        let startLabel = start.formatted(.dateTime.month(.abbreviated).day())
        if calendar.component(.month, from: start) == calendar.component(.month, from: end) {
            return "\(startLabel)-\(calendar.component(.day, from: end))"
        }
        return "\(startLabel)-\(end.formatted(.dateTime.month(.abbreviated).day()))"
    }
}
