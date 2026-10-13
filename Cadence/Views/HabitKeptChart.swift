import Charts
import SwiftUI

/// The habits page's graph: a bar a day across the stretch, as tall as the
/// habits kept that day, stacked in the colours of the habits that were.
///
/// Thin bars, a hairline grid, and the labels in the page's own greys.
/// Tapping a day — or on the Mac, hovering over it — says it.
struct HabitKeptChart: View {
    let state: AppState
    let habits: [Habit]
    let period: PeriodRow
    let now: Date
    var lockedBefore: Date? = nil

    var body: some View {
        let today = Calendar.current.startOfDay(for: now)
        let buckets = period.days.filter { $0.date <= today }.map { row in
            ChartBucket(date: row.date, segments: ChartData.habitSegments(
                habits: habits, habitStore: state.habitStore, dayKeys: [row.key]))
        }
        let ceiling = max(1, habits.count)

        StackedBarChart(
            title: "Habits kept a day",
            buckets: buckets, unit: .day,
            lockedBefore: lockedBefore,
            ceiling: Double(ceiling),
            yTicks: ChartData.wholeTicks(ceiling).map(Double.init),
            axisLabel: { "\(Int($0))" },
            caption: { bucket in
                "\(bucket.date.formatted(.dateTime.month(.abbreviated).day())) · "
                    + "\(Int(bucket.total)) of \(habits.count)"
            }
        )
    }
}

// MARK: - The stacked bar chart

/// One part of a bar: whatever it stands for, in its colour.
struct ChartSegment: Identifiable {
    let id: String
    let color: Color
    let value: Double
}

/// One bar: a day, or a week or a month of them, its parts stacked bottom
/// up in the order given.
struct ChartBucket: Identifiable {
    let date: Date
    let segments: [ChartSegment]

    var id: Date { date }
    var total: Double { segments.reduce(0) { $0 + $1.value } }
}

/// A bar for each day, week or month, stacked by colour, with its title over
/// it and — while a bar is tapped or hovered over — that bar's figure beside
/// the title. Shared by the Habits page's graph and the Summary page's.
///
/// The axis always runs the whole stretch handed to it, so a month still
/// being lived draws its days to come as room rather than closing up.
struct StackedBarChart: View {
    let title: String
    let buckets: [ChartBucket]
    /// What one bar covers.
    let unit: Calendar.Component
    /// Bars starting before this are the locked days: not drawn — a panel
    /// saying why takes their place — and passed over by a tap or the
    /// pointer, so their figures aren't said either.
    var lockedBefore: Date? = nil
    /// The top of the scale, or nil to fit the tallest bar.
    var ceiling: Double? = nil
    /// Where the scale's lines go, or nil to let the chart choose.
    var yTicks: [Double]? = nil
    /// A figure on the scale.
    let axisLabel: (Double) -> String
    /// What a picked bar says.
    let caption: (ChartBucket) -> String
    var height: CGFloat = 170
    @State private var selectedDate: Date?

    var body: some View {
        let calendar = Calendar.current
        // Scaled to the open bars alone, so the locked days' tallest can't
        // be read off the axis.
        let top = max(ceiling ?? (buckets.filter { !isLocked($0.date) }.map(\.total).max() ?? 0), 1)
        let domainEnd = buckets.last.flatMap { calendar.date(byAdding: unit, value: 1, to: $0.date) }
        let selected = selectedDate.flatMap(bucket(containing:))

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let selected {
                    Text(caption(selected))
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            GeometryReader { geo in
                // Bars no thicker than 18pt, so a short stretch on a wide
                // window is bars with air between them rather than a wall.
                let slot = geo.size.width / CGFloat(max(1, buckets.count))
                let barWidth = max(1.5, min(18, slot * 0.7))
                Chart {
                    if let lockedBefore, let first = buckets.first?.date, first < lockedBefore {
                        RectangleMark(xStart: .value("Date", first), xEnd: .value("Date", lockedBefore),
                                      yStart: .value("Value", 0), yEnd: .value("Value", top))
                            .foregroundStyle(Theme.cellEmpty.opacity(0.6))
                            .cornerRadius(6)
                            .annotation(position: .overlay, alignment: .center) {
                                Label(LockedDays.message(before: lockedBefore), systemImage: "lock.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                    }
                    ForEach(buckets.filter { !isLocked($0.date) }) { bucket in
                        ForEach(bucket.segments) { segment in
                            BarMark(x: .value("Date", bucket.date, unit: unit),
                                    y: .value("Value", segment.value),
                                    width: .fixed(barWidth))
                                .foregroundStyle(segment.color.opacity(
                                    selected == nil || selected?.date == bucket.date ? 1 : 0.45))
                        }
                    }
                }
                .chartXScale(domain: (buckets.first?.date ?? Date())...(domainEnd ?? Date()))
                .chartYScale(domain: 0...top)
                .chartYAxis {
                    if let yTicks {
                        AxisMarks(position: .leading, values: yTicks) { value in
                            AxisGridLine().foregroundStyle(Theme.divider)
                            AxisValueLabel {
                                if let figure = value.as(Double.self) {
                                    Text(axisLabel(figure)).foregroundStyle(Theme.textTertiary)
                                }
                            }
                        }
                    } else {
                        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                            AxisGridLine().foregroundStyle(Theme.divider)
                            AxisValueLabel {
                                if let figure = value.as(Double.self) {
                                    Text(axisLabel(figure)).foregroundStyle(Theme.textTertiary)
                                }
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: unit, count: xStride(buckets.count))) { _ in
                        AxisValueLabel(format: unit == .month
                                       ? .dateTime.month(.abbreviated)
                                       : .dateTime.month(.abbreviated).day())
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
                                let picked = date(at: location, proxy: proxy, in: overlay)
                                    .flatMap(bucket(containing:))?.date
                                selectedDate = picked == selected?.date ? nil : picked
                            }
                            #if os(macOS)
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    selectedDate = date(at: location, proxy: proxy, in: overlay)
                                case .ended:
                                    selectedDate = nil
                                }
                            }
                            #endif
                    }
                }
            }
            .frame(height: height)
        }
    }

    private func isLocked(_ date: Date) -> Bool {
        lockedBefore.map { date < $0 } ?? false
    }

    /// The bar a moment falls in: the last one starting at or before it, as
    /// long as the moment is inside that bar's day, week or month — and the
    /// bar isn't one of the locked days.
    private func bucket(containing date: Date) -> ChartBucket? {
        guard let bucket = buckets.last(where: { $0.date <= date }),
              !isLocked(bucket.date),
              let end = Calendar.current.date(byAdding: unit, value: 1, to: bucket.date),
              date < end else { return nil }
        return bucket
    }

    /// The moment under a point on the chart, if the point is over the plot.
    private func date(at location: CGPoint, proxy: ChartProxy, in geometry: GeometryProxy) -> Date? {
        guard let plot = proxy.plotFrame else { return nil }
        let x = location.x - geometry[plot].origin.x
        return proxy.value(atX: x)
    }

    /// About five labels along the bottom, whatever the stretch.
    private func xStride(_ count: Int) -> Int {
        max(1, Int((Double(count) / 5).rounded(.up)))
    }
}

// MARK: - What the bars are made of

/// The parts the graphs stack, worked out from the stores.
enum ChartData {

    /// The habits kept over `dayKeys`, each in its own colour, as a day's
    /// worth on average — over one day, simply whether it was kept.
    static func habitSegments(habits: [Habit], habitStore: HabitStore,
                              dayKeys: [String]) -> [ChartSegment] {
        guard !dayKeys.isEmpty else { return [] }
        return habits.compactMap { habit in
            let kept = dayKeys.filter { habitStore.isCompleted(habit.id, on: $0) }.count
            guard kept > 0 else { return nil }
            return ChartSegment(id: habit.id, color: habit.color,
                                value: Double(kept) / Double(dayKeys.count))
        }
    }

    /// The hours logged over `dayKeys`, type by type in each type's colour,
    /// as a day's worth on average.
    static func sessionSegments(dayKeys: [String], statsByDay: [String: DailyStats],
                                sessionTypeStore: SessionTypeStore) -> [ChartSegment] {
        guard !dayKeys.isEmpty else { return [] }
        let order = sessionTypeStore.orderedTypes.map(\.id)
        var minutes: [String: Int] = [:]
        for key in dayKeys {
            for entry in statsByDay[key]?.sessionLog ?? [] where !entry.isNote {
                minutes[SessionTypeConfig.canonicalTypeId(entry.category), default: 0]
                    += entry.durationMinutes
            }
        }
        let ids = order.filter { minutes[$0] != nil }
            + minutes.keys.filter { !order.contains($0) }.sorted()
        return ids.compactMap { id in
            guard let total = minutes[id], total > 0 else { return nil }
            return ChartSegment(id: id,
                                color: sessionTypeStore.displayConfig(for: id)?.color ?? Theme.textSecondary,
                                value: Double(total) / 60 / Double(dayKeys.count))
        }
    }

    /// The hours slept over the nights of `dayKeys` that were logged, on
    /// average — nothing at all when none were.
    static func sleepSegments(dayKeys: [String], sleepStore: SleepStore) -> [ChartSegment] {
        let nights = dayKeys.compactMap { sleepStore.nightDuration(forDayKey: $0) }
        guard !nights.isEmpty else { return [] }
        let hours = Double(nights.reduce(0, +)) / 60 / Double(nights.count)
        return [ChartSegment(id: "sleep", color: Theme.nightBright, value: hours)]
    }

    /// Clean whole-number ticks up to `ceiling`.
    static func wholeTicks(_ ceiling: Int) -> [Int] {
        let step = ceiling <= 5 ? 1 : (ceiling <= 10 ? 2 : 5)
        return Array(stride(from: 0, through: ceiling, by: step))
    }
}
