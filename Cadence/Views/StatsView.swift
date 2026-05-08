import SwiftUI

struct StatsView: View {
    let stats: DailyStats

    var body: some View {
        VStack(spacing: 12) {
            Text("Today's Stats")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                StatCard(title: "Focus Time", value: "\(stats.totalFocusMinutes)m", icon: "target", color: .accentColor)
                StatCard(title: "Break Time", value: "\(stats.totalBreakMinutes)m", icon: "cup.and.saucer", color: .orange)
                StatCard(title: "Sessions", value: "\(stats.totalSessions)", icon: "checkmark.circle", color: .green)
                StatCard(title: "Standing", value: "\(stats.totalStandingMinutes)m", icon: "figure.stand", color: .purple)
            }
        }
        .padding()
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
            Text(value)
                .font(.title2.weight(.semibold).monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(color.opacity(0.08))
        )
    }
}
