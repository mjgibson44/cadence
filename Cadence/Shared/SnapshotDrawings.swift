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
