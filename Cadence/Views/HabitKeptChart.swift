import Charts
import SwiftUI

/// The habits page's graph: a bar a day across the stretch. With all habits,
/// how many were kept that day; with one picked, whether it was. The picker
/// above it is every habit, by icon, and All.
///
/// One series at a time, so one colour and no legend — the habits' purple
/// for all of them, a habit's own colour for it alone, as everywhere else on
/// the page. Thin bars rounded only at the top, a hairline grid, and the
/// labels in the page's own greys. Tapping a day — or on the Mac, hovering
/// over it — says it.
struct HabitKeptChart: View {
    let state: AppState
    let habits: [Habit]
    let period: PeriodRow
    let now: Date
    /// The habit graphed, or nil for all of them.
    @State private var habitId: String?
    @State private var selectedDate: Date?

    private struct Day: Identifiable {
        let date: Date
        let key: String
        let kept: Int
        var id: String { key }
    }

    var body: some View {
        let habit = habitId.flatMap { id in habits.first { $0.id == id } }
        let today = Calendar.current.startOfDay(for: now)
        let days = period.days.filter { $0.date <= today }.map { row in
            Day(date: row.date, key: row.key,
                kept: habit.map { state.habitStore.isCompleted($0.id, on: row.key) ? 1 : 0 }
                    ?? state.habitStore.completedCount(on: row.key))
        }
        let ceiling = habit == nil ? max(1, habits.count) : 1
        let color = habit?.color ?? Theme.typePurple

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(habit.map { "\($0.name), day by day" } ?? "Habits kept a day")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let selected = selectedDate.flatMap({ date in days.first { Calendar.current.isDate($0.date, inSameDayAs: date) } }) {
                    Text(caption(for: selected, habit: habit))
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            picker
            GeometryReader { geo in
                // Bars no thicker than 18pt, so a short stretch on a wide
                // window is bars with air between them rather than a wall.
                let slot = geo.size.width / CGFloat(max(1, days.count))
                let barWidth = max(1.5, min(18, slot * 0.7))
                Chart(days) { day in
                    BarMark(x: .value("Day", day.date, unit: .day),
                            y: .value("Kept", day.kept),
                            width: .fixed(barWidth))
                        .foregroundStyle(color.opacity(selectedDate == nil
                            || Calendar.current.isDate(day.date, inSameDayAs: selectedDate!) ? 1 : 0.45))
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: min(3, barWidth / 2),
                                                          topTrailingRadius: min(3, barWidth / 2)))
                }
                .chartYScale(domain: 0...ceiling)
                .chartYAxis {
                    if habit == nil {
                        AxisMarks(position: .leading, values: yTicks(ceiling)) { _ in
                            AxisGridLine().foregroundStyle(Theme.divider)
                            AxisValueLabel().foregroundStyle(Theme.textTertiary)
                        }
                    } else {
                        AxisMarks(position: .leading, values: [0]) { _ in
                            AxisGridLine().foregroundStyle(Theme.divider)
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xStride(days.count))) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                // Tap a bar to have it said — again to let it go — and on
                // the Mac, hover over one.
                .chartOverlay { proxy in
                    GeometryReader { overlay in
                        Rectangle()
                            .fill(.clear)
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                let picked = day(at: location, proxy: proxy, in: overlay)
                                selectedDate = picked == selectedDate ? nil : picked
                            }
                            #if os(macOS)
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    selectedDate = day(at: location, proxy: proxy, in: overlay)
                                case .ended:
                                    selectedDate = nil
                                }
                            }
                            #endif
                    }
                }
            }
            .frame(height: 170)
        }
    }

    /// All, then each habit by its icon in its own colour: one choice, lit.
    private var picker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                choice(isSelected: habitId == nil, label: "All habits") {
                    Text("All")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 12)
                } action: { habitId = nil }
                ForEach(habits) { habit in
                    choice(isSelected: habitId == habit.id, label: habit.name) {
                        TypeIcon(symbol: habit.icon, size: 15)
                            .foregroundStyle(habit.color)
                            .frame(width: Theme.controlHeight)
                    } action: { habitId = habit.id }
                }
            }
        }
    }

    private func choice<Label: View>(isSelected: Bool, label: String,
                                     @ViewBuilder content: () -> Label,
                                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            content()
                .frame(minWidth: Theme.controlHeight, minHeight: Theme.controlHeight)
                .background(Capsule().fill(isSelected ? Theme.controlHover : Theme.control))
                .overlay {
                    if isSelected { Capsule().strokeBorder(Theme.textPrimary.opacity(0.35), lineWidth: 1) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func caption(for day: Day, habit: Habit?) -> String {
        let date = day.date.formatted(.dateTime.month(.abbreviated).day())
        if habit != nil { return "\(date) · \(day.kept == 1 ? "Kept" : "Not kept")" }
        return "\(date) · \(day.kept) of \(habits.count)"
    }

    /// The day under a point on the chart, if the point is over the plot.
    private func day(at location: CGPoint, proxy: ChartProxy, in geometry: GeometryProxy) -> Date? {
        guard let plot = proxy.plotFrame else { return nil }
        let x = location.x - geometry[plot].origin.x
        guard let date: Date = proxy.value(atX: x) else { return nil }
        return Calendar.current.startOfDay(for: date)
    }

    /// Clean whole-number ticks up to the number of habits.
    private func yTicks(_ ceiling: Int) -> [Int] {
        let step = ceiling <= 5 ? 1 : (ceiling <= 10 ? 2 : 5)
        return Array(stride(from: 0, through: ceiling, by: step))
    }

    /// About five dates along the bottom, whatever the stretch.
    private func xStride(_ count: Int) -> Int {
        max(1, Int((Double(count) / 5).rounded(.up)))
    }
}
