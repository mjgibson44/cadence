import SwiftUI

struct StatsGrid: View {
    let title: String
    let stats: DailyStats
    let sessionTypeStore: SessionTypeStore
    let showGoals: Bool

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 2)

            VStack(spacing: 6) {
                // Dynamic type rows from session log
                ForEach(sessionTypeStore.orderedTypes) { config in
                    let minutes = stats.minutes(for: config.id)
                    let hasGoal = showGoals && config.dailyGoalMinutes > 0
                    StatRow(
                        icon: config.icon,
                        label: config.name,
                        value: TimeFormatting.statsDuration(minutes: minutes),
                        goal: hasGoal ? TimeFormatting.statsDuration(minutes: config.dailyGoalMinutes) : nil,
                        progress: hasGoal ? Double(minutes) / Double(config.dailyGoalMinutes) : nil,
                        color: config.color,
                        showGoalColumns: showGoals
                    )
                }

                StatRow(
                    icon: "chair.fill",
                    label: "Sitting",
                    value: TimeFormatting.statsDuration(minutes: stats.totalSittingMinutes),
                    goal: nil,
                    progress: nil,
                    color: .secondary,
                    showGoalColumns: showGoals
                )
                StatRow(
                    icon: "figure.stand",
                    label: "Standing",
                    value: TimeFormatting.statsDuration(minutes: stats.totalStandingMinutes),
                    goal: nil,
                    progress: nil,
                    color: .teal,
                    showGoalColumns: showGoals
                )
                StatRow(
                    icon: "arrow.left.arrow.right",
                    label: "Sit:Stand",
                    value: ratioText,
                    goal: showGoals ? "\(String(format: "%.0f", Constants.Goals.sitStandRatio)):1" : nil,
                    progress: showGoals ? ratioProgress : nil,
                    color: .indigo,
                    showGoalColumns: showGoals
                )
            }
        }
        .padding(.bottom, 10)
    }

    private var ratioText: String {
        guard let ratio = stats.sitStandRatio else { return "--" }
        return String(format: "%.1f:1", ratio)
    }

    private var ratioProgress: Double? {
        guard let ratio = stats.sitStandRatio else { return nil }
        guard ratio > 0 else { return 1.0 }
        return min(1.0, Constants.Goals.sitStandRatio / ratio)
    }
}

private struct StatRow: View {
    let icon: String
    let label: String
    let value: String
    let goal: String?
    let progress: Double?
    let color: Color
    let showGoalColumns: Bool

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(color)
                    .frame(width: 16, alignment: .center)
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if showGoalColumns {
                Capsule()
                    .fill(Color.secondary.opacity(progress != nil ? 0.15 : 0))
                    .overlay(alignment: .leading) {
                        if let progress {
                            GeometryReader { geo in
                                Capsule()
                                    .fill(color)
                                    .frame(width: geo.size.width * min(1.0, max(0, progress)))
                            }
                        }
                    }
                    .frame(width: 40, height: 4)
                    .clipShape(Capsule())

                Text(value)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .frame(width: 62, alignment: .trailing)
            } else {
                Text(value)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}
