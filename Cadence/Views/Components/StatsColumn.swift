import SwiftUI

struct StatsColumn: View {
    @Bindable var state: AppState

    private var statsStore: StatsStore { state.statsStore }
    private var sessionTypeStore: SessionTypeStore { state.sessionTypeStore }
    private var activeSession: Session? { state.activeSession }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        return f
    }()

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                if state.autoModeEnabled {
                    DayScheduleSection(state: state)
                }
                StatsGrid(title: "Today", stats: statsStore.today, sessionTypeStore: sessionTypeStore, showGoals: true)

                VStack(spacing: 4) {
                    Text("Today's Sessions")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 2)

                    if activeSession == nil && statsStore.today.sessionLog.isEmpty {
                        Text("No sessions today yet.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        VStack(spacing: 4) {
                            ForEach(statsStore.today.sessionLog) { entry in
                                let resolved = resolveEntry(entry)
                                SessionLogRow(
                                    icon: resolved.icon,
                                    name: resolved.name,
                                    color: resolved.color,
                                    durationMinutes: entry.durationMinutes,
                                    timeRange: "\(Self.timeFormatter.string(from: entry.startDate))\u{2013}\(Self.timeFormatter.string(from: entry.endDate))",
                                    durationText: TimeFormatting.statsDuration(minutes: entry.durationMinutes)
                                )
                            }

                            if let session = activeSession {
                                let resolved = resolveTypeId(session.typeId)
                                SessionLogRow(
                                    icon: resolved.icon,
                                    name: resolved.name,
                                    color: resolved.color,
                                    durationMinutes: Int(session.elapsed / 60),
                                    timeRange: "Active",
                                    durationText: TimeFormatting.statsDuration(minutes: Int(session.elapsed / 60))
                                )
                            }
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 10)
            }
            .padding(40)
        }
        .background(Color.primary.opacity(0.03))
    }

    private func resolveEntry(_ entry: SessionEntry) -> (icon: String, name: String, color: Color) {
        resolveTypeId(entry.category)
    }

    private func resolveTypeId(_ typeId: String) -> (icon: String, name: String, color: Color) {
        if let config = sessionTypeStore.config(for: typeId) {
            return (config.icon, config.name, config.color)
        }
        if let legacy = SessionTypeConfig.legacyDefaults[typeId] {
            return (legacy.icon, legacy.name, legacy.color.color)
        }
        return ("questionmark", typeId, .secondary)
    }
}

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

private struct ScheduleSection: View {
    let schedule: DaySchedule
    let sessionTypeStore: SessionTypeStore

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        return f
    }()

    var body: some View {
        VStack(spacing: 4) {
            Text("Today's Schedule")
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 2)

            VStack(spacing: 4) {
                ForEach(Array(schedule.entries.enumerated()), id: \.element.id) { idx, entry in
                    ScheduleRow(
                        entry: entry,
                        config: sessionTypeStore.config(for: entry.typeId),
                        isPast: idx < schedule.currentIndex,
                        isCurrent: idx == schedule.currentIndex,
                        timeText: Self.timeFormatter.string(from: entry.startTime)
                    )
                }
            }
        }
        .padding(.bottom, 10)
    }
}

private struct ScheduleRow: View {
    let entry: ScheduleEntry
    let config: SessionTypeConfig?
    let isPast: Bool
    let isCurrent: Bool
    let timeText: String

    private var isCalendarEvent: Bool { entry.source == .calendarEvent }

    private var color: Color {
        if isCalendarEvent { return .secondary }
        return config?.color ?? .blue
    }

    private var icon: String {
        if isCalendarEvent { return "calendar" }
        return config?.icon ?? "clock"
    }

    private var title: String {
        if isCalendarEvent { return entry.eventTitle ?? "Meeting" }
        return config?.name ?? entry.typeId.capitalized
    }

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color)
                .frame(width: 3, height: 18)
                .opacity(isPast ? 0.3 : 1)

            Image(systemName: icon)
                .font(.caption2)
                .foregroundStyle(color)
                .frame(width: 16, alignment: .center)
                .opacity(isPast ? 0.4 : 1)

            Text(title)
                .font(.caption.weight(isCurrent ? .semibold : .regular))
                .foregroundStyle(isPast ? .tertiary : (isCurrent ? .primary : .secondary))
                .lineLimit(1)

            Spacer()

            Text(timeText)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(isPast ? .tertiary : .secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct SessionLogRow: View {
    let icon: String
    let name: String
    let color: Color
    let durationMinutes: Int
    let timeRange: String
    let durationText: String

    private static let baseHeight: CGFloat = 14
    private static let maxHeight: CGFloat = 56

    private var rowHeight: CGFloat {
        let extraMinutes = max(0, CGFloat(durationMinutes) - 15)
        let scaled = Self.baseHeight * pow(1.5, extraMinutes / 15)
        return min(scaled, Self.maxHeight)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color)
                .frame(width: 3)

            HStack(alignment: .top, spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.caption2)
                        .foregroundStyle(color)
                        .frame(width: 16, alignment: .center)
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(timeRange)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .frame(width: 80, alignment: .trailing)

                Text(durationText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .frame(width: 62, alignment: .trailing)
            }
        }
        .frame(height: rowHeight, alignment: .top)
    }
}
