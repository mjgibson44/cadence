import SwiftUI

// The pieces of a day and of a habit's run that both the widgets and the
// phone's Home cards draw. They read a `WidgetSnapshot` — the app builds one
// for its own cards exactly as it does for the widgets.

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

/// The checkbox, at widget scale: `CheckBox` in the app, minus the animation a
/// widget cannot run.
struct HabitTick: View {
    let isOn: Bool
    let color: Color
    let size: CGFloat
    /// The widgets ring an empty box so it reads against their background;
    /// on a card the empty fill is enough.
    var outlined = true

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.radius)
            .fill(isOn ? color : Theme.widgetCellEmpty)
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: size * 0.62, weight: .bold))
                        .foregroundStyle(Theme.onFill)
                } else if outlined {
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .strokeBorder(Theme.textPrimary.opacity(0.14), lineWidth: 1.5)
                }
            }
            .frame(width: size, height: size)
    }
}

// MARK: - Nights and days, side by side

/// A column of cells a night, an hour a cell from the bottom, against ten
/// hours — a half hour's remainder dimmed in the cell it reaches. A night
/// with nothing logged keeps its place, empty. Home's Sleep card and the
/// widgets copied from it.
struct NightBars: View {
    /// Minutes asleep, oldest night first; nil where it wasn't logged.
    let nights: [Int?]
    var gap: CGFloat = 3
    var empty: Color = Theme.cellEmpty
    private static let hours = 10

    var body: some View {
        HStack(alignment: .bottom, spacing: gap) {
            ForEach(Array(nights.enumerated()), id: \.offset) { _, night in
                let minutes = night ?? 0
                VStack(spacing: gap) {
                    ForEach((0..<Self.hours).reversed(), id: \.self) { hour in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(fill(minutes: minutes, hour: hour))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }

    private func fill(minutes: Int, hour: Int) -> Color {
        let into = minutes - hour * 60
        if into >= 60 || (hour == Self.hours - 1 && into > 0) { return Theme.nightBright }
        if into >= 30 { return Theme.nightBright.opacity(0.5) }
        return empty
    }
}

/// A bar a day, as tall as the day's logged time against the period's
/// biggest day, stacked type by type in each type's own colour. Home's
/// Sessions card and the widgets copied from it.
struct StackedDayBars: View {
    /// Each day's minutes by type, oldest day first.
    let totals: [[TypeMinutes]]
    let color: (String) -> Color
    var empty: Color = Theme.cellEmpty

    var body: some View {
        let largest = max(1, totals.map { $0.reduce(0) { $0 + $1.minutes } }.max() ?? 1)
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: totals.count > 20 ? 2 : 3) {
                ForEach(Array(totals.enumerated()), id: \.offset) { _, day in
                    let sum = day.reduce(0) { $0 + $1.minutes }
                    VStack(spacing: 0) {
                        ForEach(Array(day.reversed().enumerated()), id: \.offset) { _, part in
                            Rectangle()
                                .fill(color(part.typeId))
                                .frame(height: geo.size.height * Double(part.minutes) / Double(largest))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: sum == 0 ? 3 : nil)
                    .background(sum == 0 ? empty : .clear)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}
