import SwiftUI

/// Days Lantern holds back until it's unlocked, drawn the same way wherever
/// a run of days reaches back past the free fortnight: not the days
/// themselves — they aren't drawn at all — but a quiet panel in their place
/// saying why they aren't there. Shared with the widgets, which do the same.
enum LockedDays {
    /// How many days, ending today, Lantern shows without the unlock. Kept
    /// here rather than on `HistoryWindow` so the widgets can say it too.
    static let freeDays = 14

    /// "Before Sep 28 — unlock to see", for a panel standing in for the
    /// days before `date`.
    static func message(before date: Date) -> String {
        "Before \(date.formatted(.dateTime.month(.abbreviated).day())) — unlock to see"
    }
}

extension View {
    /// A run of equal day slots — a habit's cells, a bar a night — whose first
    /// `locked` of `total` give way to a panel saying why. `gap` is the run's
    /// spacing, so the panel ends between two slots rather than through one.
    func lockingLeading(_ locked: Int, of total: Int, gap: CGFloat, message: String) -> some View {
        modifier(LockedLeading(locked: min(locked, total), total: total, gap: gap, message: message))
    }
}

private struct LockedLeading: ViewModifier {
    let locked: Int
    let total: Int
    let gap: CGFloat
    let message: String

    func body(content: Content) -> some View {
        if locked <= 0 || total <= 0 {
            content
        } else {
            content
                // Only the open days are drawn; the panel takes the rest.
                .mask(alignment: .leading) { side(open: true) }
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        LockedPanel(message: message)
                            .frame(width: max(0, edge(geo.size.width) - gap / 2))
                    }
                }
        }
    }

    /// Where the locked slots end and the open ones begin, in the middle of
    /// the gap between them.
    private func edge(_ width: CGFloat) -> CGFloat {
        let slot = (width - gap * CGFloat(total - 1)) / CGFloat(total)
        return CGFloat(locked) * (slot + gap) - gap / 2
    }

    private func side(open: Bool) -> some View {
        GeometryReader { geo in
            let edge = edge(geo.size.width)
            Rectangle()
                .frame(width: open ? max(0, geo.size.width - edge) : edge)
                .frame(maxWidth: .infinity, alignment: open ? .trailing : .leading)
        }
    }
}

/// The panel standing in for locked days: a lock and a line, on a quiet
/// fill the shape of what it replaces.
struct LockedPanel: View {
    let message: String
    var fontSize: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Theme.cellEmpty.opacity(0.6))
            .overlay {
                Label(message, systemImage: "lock.fill")
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 8)
            }
            .accessibilityElement(children: .combine)
    }
}
