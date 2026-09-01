import SwiftUI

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

/// The floating button the Day and Week pages surface once they've been
/// scrolled away from the present — "Back to today", "Back to this week".
struct ScrollBackButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: 15, weight: .semibold))
                Image(systemName: "arrow.down")
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundStyle(Theme.onFill)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .padding(.bottom, 14)
        .transition(.opacity)
    }
}
