import SwiftUI
import WidgetKit

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

// MARK: - The day as a ribbon

/// One day across a 24-hour track, drawn as continuous proportional segments.
///
/// Deliberately *not* the app's five-minute blocks: 288 of them across a
/// medium widget is about a point each. Segments keep the real proportions and
/// carry a minimum width instead, so a ten-minute break still shows as a tick
/// rather than disappearing into a rounding error. The large sizes, which have
/// the room, go back to blocks.
struct DayRibbon: View {
    let painter: DayPainter
    var height: CGFloat = 12
    /// Narrower than this and a short session is invisible rather than small.
    private static let minimumSegment: CGFloat = 1.5

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Rectangle().fill(painter.isFuture ? Theme.widgetCellFuture : Theme.widgetCellEmpty)

                ForEach(painter.day?.sleep ?? [], id: \.self) { span in
                    segment(span, Theme.nightDim, 1, width)
                }

                // The rest of today, before anything that has happened in it,
                // so a logged session still paints over the top.
                if painter.isToday {
                    Rectangle()
                        .fill(Theme.widgetCellFuture)
                        .frame(width: max(0, width * (1 - Double(painter.nowMinute) / 1440)))
                        .offset(x: width * Double(painter.nowMinute) / 1440)
                }
                if let planned = painter.plannedActive, let color = painter.activeColor {
                    segment(planned, color, 0.32, width)
                }

                ForEach(painter.day?.spans ?? []) { span in
                    segment(span.span,
                            painter.snapshot.type(span.typeId)?.color ?? Theme.textSecondary,
                            1, width)
                }
                if let lived = painter.livedActive, let color = painter.activeColor {
                    segment(lived, color, 1, width)
                }

                if painter.isToday {
                    Rectangle()
                        .fill(Theme.textPrimary)
                        .frame(width: 1)
                        .offset(x: width * Double(painter.nowMinute) / 1440)
                        .opacity(0.85)
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private func segment(_ span: MinuteSpan, _ color: Color,
                         _ opacity: Double, _ width: CGFloat) -> some View {
        let parts = span.fraction
        return RoundedRectangle(cornerRadius: Theme.radius)
            .fill(color)
            .opacity(opacity)
            .frame(width: max(Self.minimumSegment, width * parts.length))
            .offset(x: width * parts.start)
    }
}

// MARK: - The day as blocks

/// The app's own grid: one block per quarter hour, filled with whatever
/// covered its middle. Only worth drawing where there is room for 96 of them
/// to be more than a hairline each.
struct DayBlocks: View {
    let painter: DayPainter
    var count: Int = 96

    var body: some View {
        let width = 1440 / count
        HStack(spacing: 1) {
            ForEach(0..<count, id: \.self) { index in
                let minute = index * width + width / 2
                let fill = painter.fill(at: minute)
                RoundedRectangle(cornerRadius: 1)
                    .fill(fill?.color ?? painter.emptyFill(at: minute))
                    .opacity(fill?.opacity ?? 1)
            }
        }
    }
}

// MARK: - The day as a column

/// The Day page's hour column: 24 rows down, the hour sliced across. Numbered
/// every six hours — often enough to place yourself, rarely enough not to
/// become a wall of digits.
struct HourColumn: View {
    let painter: DayPainter
    /// Twelve five-minute cells where there's width for them; four otherwise.
    var cellsPerHour: Int = 12
    var labelWidth: CGFloat = 15
    var labelSize: CGFloat = 8

    var body: some View {
        // Twenty-four rows have to fit whatever height is going, and an hour
        // label is taller than the row it names — 142pt of widget over 24
        // rows is about 5pt each. So the rows are measured from the space
        // available and the label is allowed to overflow its own row: only
        // every sixth is drawn, so it overflows into blank neighbours.
        GeometryReader { geo in
            let spacing: CGFloat = 1
            let rowHeight = max(1.5, (geo.size.height - spacing * 23) / 24)
            VStack(spacing: spacing) {
                ForEach(0..<24, id: \.self) { hour in
                    HStack(spacing: 6) {
                        Text(label(hour))
                            .font(.system(size: labelSize))
                            .foregroundStyle(Theme.textTertiary)
                            .fixedSize()
                            .frame(width: labelWidth, height: rowHeight, alignment: .trailing)
                        HStack(spacing: 1.5) {
                            ForEach(0..<cellsPerHour, id: \.self) { slot in
                                let minute = hour * 60 + (slot * 60 / cellsPerHour) + 30 / cellsPerHour
                                let fill = painter.fill(at: minute)
                                RoundedRectangle(cornerRadius: 1)
                                    .fill(fill?.color ?? painter.emptyFill(at: minute))
                                    .opacity(fill?.opacity ?? 1)
                            }
                        }
                        .frame(height: rowHeight)
                    }
                    .frame(height: rowHeight)
                }
            }
        }
    }

    private func label(_ hour: Int) -> String {
        guard hour % 6 == 0 else { return "" }
        if hour == 0 { return "12a" }
        if hour == 12 { return "12p" }
        return "\(hour % 12)\(hour < 12 ? "a" : "p")"
    }
}

// MARK: - Habits

/// The streak chip: the habit's colour while the run is alive, `cellEmpty` at
/// zero, so a lapse reads as an absence rather than as the number nought.
struct StreakChip: View {
    let streak: Int
    let color: Color
    let width: CGFloat
    var fontSize: CGFloat = 10.5
    /// Pinned by grids that line their cells up with it; its own padding
    /// otherwise.
    var height: CGFloat?

    var body: some View {
        Text("\(streak)")
            .font(.system(size: fontSize, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(streak > 0 ? Theme.onFill : Theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.vertical, height == nil ? 3 : 0)
            .frame(width: width, height: height)
            .background(streak > 0 ? color : Theme.widgetCellEmpty)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }
}

/// Every chip in a block takes the widest figure's width, so a three-digit run
/// grows the whole column rather than one row of it and the tick boxes stay in
/// line. `DayLayout.streakWidth` does exactly this in the app.
func streakWidth(for habits: [HabitBrief]) -> CGFloat {
    let digits = habits.map { String($0.streak).count }.max() ?? 1
    return max(19, CGFloat(digits) * 6.5 + 10)
}

/// `DayView`'s habit row: the icon in the habit's colour, its name, the tick
/// box tinted to match, and the streak chip closing the row.
///
/// The box is a real `Toggle(isOn:intent:)` — the whole point of a habit
/// widget is ticking the thing without opening the app.
struct HabitRowView: View {
    let habit: HabitBrief
    let dateKey: String
    let streakColumn: CGFloat
    var nameSize: CGFloat = 11.5
    var tickSize: CGFloat = 15

    var body: some View {
        HStack(spacing: 7) {
            TypeIcon(symbol: habit.icon, size: 12)
                .foregroundStyle(habit.color)
            Text(habit.name)
                .font(.system(size: nameSize))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Button(intent: ToggleHabitIntent(habitId: habit.id, dateKey: dateKey,
                                             completed: !habit.keptToday)) {
                HabitTick(isOn: habit.keptToday, color: habit.color, size: tickSize)
            }
            .buttonStyle(.plain)
            StreakChip(streak: habit.streak, color: habit.color, width: streakColumn)
        }
    }
}

/// The checkbox, at widget scale: `CheckBox` in the app, minus the animation a
/// widget cannot run.
struct HabitTick: View {
    let isOn: Bool
    let color: Color
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.radius)
            .fill(isOn ? color : Theme.widgetCellEmpty)
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: size * 0.62, weight: .bold))
                        .foregroundStyle(Theme.onFill)
                } else {
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .strokeBorder(Theme.textPrimary.opacity(0.14), lineWidth: 1.5)
                }
            }
            .frame(width: size, height: size)
    }
}

/// One habit's week as day cells, in that habit's own colour. Days the week
/// hasn't reached are drawn as unlived rather than as missed.
struct HabitWeekCells: View {
    let habit: HabitBrief
    let snapshot: WidgetSnapshot
    var cell: CGFloat = 15
    var spacing: CGFloat = 3
    var spread = false

    var body: some View {
        let week = habit.week(in: snapshot)
        HStack(spacing: spread ? 0 : spacing) {
            ForEach(Array(week.enumerated()), id: \.offset) { _, kept in
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(kept == true ? habit.color
                          : (kept == nil ? Theme.widgetCellFuture : Theme.widgetCellEmpty))
                    // The square keeps its size either way; spreading centres
                    // it in its share of the row rather than stretching it,
                    // which is what ran the cells together into one bar.
                    .frame(width: cell, height: cell)
                    .frame(maxWidth: spread ? .infinity : nil)
            }
        }
    }
}

// MARK: - Small shared pieces

/// The quarter marks under a ribbon. Four evenly spaced labels and the
/// midnight at each end, so a block can be placed without counting.
struct DayAxis: View {
    var body: some View {
        HStack(spacing: 0) {
            mark("12a"); Spacer(minLength: 0)
            mark("6a");  Spacer(minLength: 0)
            mark("12p"); Spacer(minLength: 0)
            mark("6p");  Spacer(minLength: 0)
            mark("12a")
        }
    }

    private func mark(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 9))
            .foregroundStyle(Theme.textTertiary)
    }
}

/// A section label: the same quiet, tracked-out caps the cards use.
struct WidgetHeader: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack(spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

/// The type's rounded square with its icon, as the session bar draws it.
struct TypeChip: View {
    let type: TypeBrief
    var size: CGFloat = 20

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.radius)
            .fill(type.color)
            .frame(width: size, height: size)
            .overlay {
                TypeIcon(symbol: type.icon, size: size * 0.55)
                    .foregroundStyle(Theme.onFill)
            }
    }
}

/// The running session's line: type, name, and a clock that ticks itself.
struct ActiveSessionLine: View {
    let active: ActiveBrief
    let type: TypeBrief
    var chip: CGFloat = 20
    var nameSize: CGFloat = 12.5

    var body: some View {
        HStack(spacing: 7) {
            TypeChip(type: type, size: chip)
            Text(type.name)
                .font(.system(size: nameSize, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            // Rendered from the target instant, so it counts down on its own:
            // no timeline entry per second, and "+5m" costs one publish
            // rather than one every second after it.
            Text(active.targetEndDate, style: .timer)
                .font(.system(size: nameSize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// How far the session has got. `ProgressView(timerInterval:)` animates on its
/// own, so this is also free of the timeline.
struct ActiveProgress: View {
    let active: ActiveBrief
    let type: TypeBrief
    var height: CGFloat = 12
    var now: Date = Date()

    var body: some View {
        let overtime = active.isOvertime(at: now)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.chip)
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(overtime ? Theme.statusWarn : type.color)
                    .frame(width: geo.size.width * (overtime ? 1 : active.progress(at: now)))
            }
        }
        .frame(height: height)
    }
}

/// What the widgets say when there is nothing to say yet — a fresh install, or
/// one that has never been opened since the widget was added.
struct WidgetEmptyState: View {
    var message = "Open Cadence to get started"

    var body: some View {
        VStack(spacing: 8) {
            TypeIcon(symbol: "clock", size: 20)
                .foregroundStyle(Theme.textTertiary)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// Every Cadence widget is the same dark card. Widgets follow the system
    /// appearance, and the app has only one — so this is fixed rather than
    /// adaptive, which keeps the twelve type colours exactly as they were
    /// tuned.
    func cadenceCard() -> some View {
        containerBackground(Theme.widgetBackground, for: .widget)
            .environment(\.colorScheme, .dark)
    }
}
