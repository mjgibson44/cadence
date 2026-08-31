import SwiftUI

struct BarSegment: Identifiable {
    let id: String
    let color: Color
    let fraction: Double
}

enum BarSegments {
    /// One segment per session type, sized as that type's share of the full
    /// 24-hour day; the gray remainder is untracked time. The in-progress
    /// session contributes its elapsed minutes so the bar moves during the
    /// day, and sleep leads the bar since the day starts asleep.
    static func forDay(
        stats: DailyStats?,
        types: [SessionTypeConfig],
        activeSession: Session? = nil,
        sleepMinutes: Int = 0,
        now: Date = Date()
    ) -> [BarSegment] {
        var minutes: [String: Double] = [:]
        if let stats {
            for entry in stats.sessionLog {
                minutes[SessionTypeConfig.canonicalTypeId(entry.category), default: 0] += entry.durationSeconds / 60
            }
        }
        if let session = activeSession, now > session.startDate {
            minutes[SessionTypeConfig.canonicalTypeId(session.typeId), default: 0]
                += now.timeIntervalSince(session.startDate) / 60
        }
        var segments: [BarSegment] = []
        if sleepMinutes >= 1 {
            segments.append(BarSegment(
                id: DayTimeline.sleepTypeId,
                // The same blue as the sleep row's cells, so the bar's leading
                // segment and the row below it read as one fact.
                color: Theme.typeBlue,
                fraction: min(1, Double(sleepMinutes) / (24 * 60))
            ))
        }
        segments += types.compactMap { config in
            guard let value = minutes[config.id], value >= 1 else { return nil }
            return BarSegment(id: config.id, color: config.color, fraction: min(1, value / (24 * 60)))
        }
        return segments
    }
}

/// Horizontal stacked bar: one rounded segment per type plus a gray
/// remainder. Used under the Day header and for every Week row.
struct TypeBar: View {
    let segments: [BarSegment]
    var height: CGFloat = 14
    var cornerRadius: CGFloat = Theme.radius

    /// Matches the day grids' cell gap, so the bar and the cells below it
    /// read as one system.
    private static let gap: CGFloat = DaySummaryLayout.cellGap
    private static let minSegmentWidth: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: Self.gap) {
                ForEach(segments) { segment in
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(segment.color)
                        .frame(width: segmentWidth(segment, totalWidth: geo.size.width))
                }
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Theme.cellEmpty)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height)
    }

    private func segmentWidth(_ segment: BarSegment, totalWidth: CGFloat) -> CGFloat {
        let gaps = CGFloat(segments.count) * Self.gap
        let usable = max(0, totalWidth - gaps)
        return max(Self.minSegmentWidth, usable * segment.fraction)
    }
}

/// The white tab that marks "now"/"today" at the window edges.
struct EdgeTab: View {
    enum Side { case leading, trailing }
    let side: Side
    var height: CGFloat = 22

    var body: some View {
        UnevenRoundedRectangle(cornerRadii: RectangleCornerRadii(
            topLeading: side == .trailing ? Theme.radius : 0,
            bottomLeading: side == .trailing ? Theme.radius : 0,
            bottomTrailing: side == .leading ? Theme.radius : 0,
            topTrailing: side == .leading ? Theme.radius : 0
        ))
        .fill(Color.white.opacity(0.9))
        .frame(width: 9, height: height)
    }
}

/// The right-hand "30 T" day label shared by the Week / Habit / Sleep rows.
/// The day number sits in a fixed slot so the weekday letters line up as a
/// centered column down the edge of the view.
struct DayRowLabel: View {
    let dayNumber: Int
    let weekdayLetter: String
    /// The pinned bottom row says "Today" instead of its date.
    var isToday: Bool = false

    var body: some View {
        if isToday {
            Text("Today")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
        } else {
            HStack(spacing: 8) {
                Text("\(dayNumber)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 24, alignment: .leading)
                Text(weekdayLetter)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 16, alignment: .center)
            }
        }
    }
}

/// The month boundary line used by the Week / Habit / Sleep lists.
struct MonthDivider: View {
    let label: String
    var labelColumnWidth: CGFloat = 64

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: labelColumnWidth, alignment: .leading)
            Rectangle()
                .fill(Color.white.opacity(0.25))
                .frame(height: 1)
        }
        .frame(height: 28)
    }
}
