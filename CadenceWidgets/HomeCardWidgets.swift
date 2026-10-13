import SwiftUI
import WidgetKit

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

// Home's cards, other than Today, as widgets: Habits, Sleep, Sessions and
// Summary. Each comes medium, with the card's four weeks, and small, with the
// newer two. The figures come out of the snapshot already added up by the
// same code the cards use, so a card and its widget never disagree.

/// How many days a card widget looks back over at a given size.
private func windowDays(wide: Bool) -> Int {
    wide ? WidgetSnapshot.windowLength : WidgetSnapshot.windowLength / 2
}

// MARK: - The card's face

/// A Home card at widget scale: its title in its colour with the window
/// beside it, then what it has to say. No chevron — the whole widget is the
/// way in.
struct CardWidgetFace<Content: View>: View {
    let title: String
    let tint: Color
    var trailing: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The card's headline figure, in the same rounded face, with its caption run
/// on beside it rather than under it — a widget has no line to spare.
struct CardWidgetFigure: View {
    let value: String
    var caption: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
            if let caption {
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}

// MARK: - Habits

/// Home's Habits card: the days kept out of possible, then each habit's
/// days in its own colour, the rightmost cell today. Kind "HabitTrail", which
/// it was before it took the card's face, so widgets already placed keep
/// their place and their picked habits.
struct HabitTrailWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "HabitTrail", intent: SelectHabitsIntent.self,
                               provider: HabitConfigurationProvider()) { entry in
            HabitTrailView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Habits")
        .description("Each habit's last four weeks, or two on the small size, and how many days were kept.")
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
    private var dayCount: Int { windowDays(wide: isWide) }
    /// The same across as down, as on the card.
    private let gap: CGFloat = 3
    /// What fits under the figure: 6 × 12 + 5 × 3 = 87 of the 87 left.
    private let habitLimit = 6

    var body: some View {
        if let snapshot = entry.snapshot, !snapshot.habits.isEmpty {
            // The figure is over every habit picked — or every habit, if
            // none were — not just the rows there's room to draw.
            let chosen = entry.habits(limit: .max)
            // Locked days aren't in the snapshot; the figure is out of the
            // open ones.
            let locked = snapshot.lockedCount(lastDays: dayCount)
            let kept = chosen.reduce(0) { $0 + $1.trail.suffix(dayCount).filter { $0 }.count }
            let possible = chosen.count * (dayCount - locked)
            CardWidgetFace(title: "Habits", tint: Theme.typePurple, trailing: "\(dayCount) days") {
                CardWidgetFigure(value: "\(Self.percent(kept, of: possible))%",
                                 caption: "kept · \(kept) of \(possible)")
                // The icons in a column of their own, so one panel can
                // stand in for every habit's locked days at once.
                HStack(spacing: 6) {
                    VStack(spacing: gap) {
                        ForEach(chosen.prefix(habitLimit)) { habit in
                            TypeIcon(symbol: habit.icon, size: 11)
                                .foregroundStyle(habit.color)
                                .frame(width: 13)
                                .frame(maxHeight: 12)
                        }
                    }
                    VStack(spacing: gap) {
                        ForEach(chosen.prefix(habitLimit)) { habit in
                            cells(habit)
                        }
                    }
                    .lockingLeading(locked, of: dayCount, gap: cellGap,
                                    message: snapshot.lockedMessage ?? "")
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        } else {
            WidgetEmptyState(message: "Add a habit in Lantern")
        }
    }

    private var cellGap: CGFloat { isWide ? gap : 2.5 }

    private func cells(_ habit: HabitBrief) -> some View {
        HStack(spacing: cellGap) {
            ForEach(Array(habit.trail.suffix(dayCount).enumerated()), id: \.offset) { _, kept in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(kept ? habit.color : Theme.widgetCellEmpty)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxHeight: 12)
    }

    /// A share as a whole percentage, the way the card rounds it.
    static func percent(_ part: Int, of whole: Int) -> Int {
        whole == 0 ? 0 : Int((Double(part) / Double(whole) * 100).rounded())
    }
}

// MARK: - Sleep

/// Home's Sleep card: last night, over the nights before it as columns of
/// hours.
struct SleepCardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SleepCard", provider: CadenceProvider()) { entry in
            SleepCardView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Sleep")
        .description("Last night, and the four weeks of nights before it — two on the small size.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SleepCardView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: CadenceEntry
    /// See `HabitWeekView.familyOverride`.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var isWide: Bool { family != .systemSmall }

    var body: some View {
        if let snapshot = entry.snapshot {
            let count = windowDays(wide: isWide)
            let nights = Array(snapshot.nights.suffix(count))
            CardWidgetFace(title: "Sleep", tint: Theme.nightBright, trailing: "\(count) nights") {
                CardWidgetFigure(value: (nights.last ?? nil).map(TimeFormatting.durationLabel) ?? "—",
                                 caption: "last night")
                NightBars(nights: nights, gap: isWide ? 2.5 : 2, empty: Theme.widgetCellEmpty)
                    .lockingLeading(snapshot.lockedCount(lastDays: count), of: count, gap: isWide ? 2.5 : 2,
                                    message: snapshot.lockedMessage ?? "")
                    .frame(maxHeight: .infinity)
            }
        } else {
            WidgetEmptyState()
        }
    }
}

// MARK: - Sessions

/// Home's Sessions card: the daily average, over a bar a day stacked in each
/// type's colour.
struct SessionsCardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SessionsCard", provider: CadenceProvider()) { entry in
            SessionsCardView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Sessions")
        .description("What a day comes to, over four weeks of days — two on the small size.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SessionsCardView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: CadenceEntry
    /// See `HabitWeekView.familyOverride`.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var isWide: Bool { family != .systemSmall }

    var body: some View {
        if let snapshot = entry.snapshot {
            let count = windowDays(wide: isWide)
            let totals = Array(snapshot.dayTotals.suffix(count))
            // Every day of a rolling window has been lived, so the average is
            // over all of them, as the card's is — all the open ones, while
            // some are locked.
            let locked = snapshot.lockedCount(lastDays: count)
            let average = totals.reduce(0) { $0 + $1.reduce(0) { $0 + $1.minutes } } / max(1, count - locked)
            CardWidgetFace(title: "Sessions", tint: Theme.accent, trailing: "\(count) days") {
                CardWidgetFigure(value: TimeFormatting.durationLabel(minutes: average),
                                 caption: "a day")
                StackedDayBars(totals: totals,
                               color: { snapshot.type($0)?.color ?? Theme.textSecondary },
                               empty: Theme.widgetCellEmpty)
                    .lockingLeading(locked, of: count, gap: count > 20 ? 2 : 3,
                                    message: snapshot.lockedMessage ?? "")
                    .frame(maxHeight: .infinity)
            }
        } else {
            WidgetEmptyState()
        }
    }
}

// MARK: - Summary

/// Home's Summary card: the time logged since the first day, and the types
/// it went to. The small size lets the icons name them.
struct SummaryCardWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SummaryCard", provider: CadenceProvider()) { entry in
            SummaryCardView(entry: entry).cadenceCard()
        }
        .configurationDisplayName("Summary")
        .description("Everything logged since the first day, and the types it went to.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SummaryCardView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    let entry: CadenceEntry
    /// See `HabitWeekView.familyOverride`.
    var familyOverride: WidgetFamily?
    private var family: WidgetFamily { familyOverride ?? environmentFamily }

    private var isWide: Bool { family != .systemSmall }

    var body: some View {
        if let snapshot = entry.snapshot {
            let all = snapshot.allTime
            // Locked, the snapshot's totals are the open fortnight's.
            let isLocked = snapshot.lockedBeforeKey != nil
            let types = all.types.prefix(4)
                .compactMap { item in snapshot.type(item.typeId).map { (type: $0, minutes: item.minutes) } }
            let largest = max(1, types.first?.minutes ?? 1)
            CardWidgetFace(title: "Summary", tint: Theme.accent,
                           trailing: !isWide ? nil
                               : isLocked ? "Last \(LockedDays.freeDays) days" : "Since \(since(all.startKey))") {
                CardWidgetFigure(value: "\(Self.hours(all.totalMinutes))h",
                                 caption: isWide || isLocked ? "logged over \(all.dayCount) days"
                                                             : "since \(since(all.startKey))")
                VStack(spacing: 7) {
                    ForEach(types, id: \.type.id) { item in
                        row(item.type, minutes: item.minutes, of: largest)
                    }
                }
                .padding(.top, 4)
                .frame(maxHeight: .infinity, alignment: .top)
                if isLocked, isWide {
                    Label("Unlock in Lantern to see all time", systemImage: "lock.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        } else {
            WidgetEmptyState()
        }
    }

    private func row(_ type: TypeBrief, minutes: Int, of largest: Int) -> some View {
        HStack(spacing: 7) {
            TypeIcon(symbol: type.icon, size: 12)
                .foregroundStyle(type.color)
                .frame(width: 14)
            if isWide {
                Text(type.name)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .frame(width: 72, alignment: .leading)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.widgetCellEmpty)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(type.color)
                        .frame(width: geo.size.width * Double(minutes) / Double(largest))
                }
            }
            .frame(height: 9)
            Text("\(Self.hours(minutes))h")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .frame(width: isWide ? 48 : 40, alignment: .trailing)
        }
    }

    /// The first day, with its year only when it isn't this one — as the
    /// card writes it.
    private func since(_ key: String) -> String {
        guard let date = DayKey.date(for: key) else { return "" }
        let calendar = Calendar.current
        return calendar.component(.year, from: date) == calendar.component(.year, from: entry.date)
            ? date.formatted(.dateTime.month(.abbreviated).day())
            : date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// Whole hours, with thousands grouped.
    private static func hours(_ minutes: Int) -> String {
        (minutes / 60).formatted(.number.grouping(.automatic))
    }
}
