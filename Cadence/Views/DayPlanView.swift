import SwiftUI

struct DayPlanView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Configure Day")
                    .font(.title3.weight(.semibold))

                Spacer()

                Button {
                    state.generateDaySchedule()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption2.weight(.semibold))
                        Text("Regenerate")
                            .font(.caption.weight(.medium))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)

                SettingsButton {
                    state.currentScreen = .settings
                }
            }
            .padding(.bottom, 16)

            // Goal summary
            if let schedule = state.daySchedule {
                GoalSummaryRow(schedule: schedule, sessionTypeStore: state.sessionTypeStore)
                    .padding(.bottom, 16)
            }

            // Schedule timeline
            if let schedule = state.daySchedule, !schedule.entries.isEmpty {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(schedule.entries) { entry in
                            ScheduleEntryRow(
                                entry: entry,
                                config: state.sessionTypeStore.config(for: entry.typeId)
                            )
                        }
                    }
                }
            } else {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("No schedule generated")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Tap Regenerate to create a schedule based on your goals and calendar.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20)
                Spacer()
            }

            Spacer()

            // Start Day button
            Button {
                state.startDay()
            } label: {
                Text("Start Day")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
            }
            .buttonStyle(.borderedProminent)
            .disabled(state.daySchedule?.entries.isEmpty ?? true)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(40)
        .onAppear {
            state.onAppear()
            if state.daySchedule == nil || state.daySchedule?.dayDate != DailyStats.todayKey() {
                state.generateDaySchedule()
            }
        }
    }
}

// MARK: - Schedule Entry Row

private struct ScheduleEntryRow: View {
    let entry: ScheduleEntry
    let config: SessionTypeConfig?

    private var isCalendarEvent: Bool { entry.source == .calendarEvent }

    private var entryColor: Color {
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
        HStack(spacing: 10) {
            // Color bar
            RoundedRectangle(cornerRadius: 2)
                .fill(entryColor)
                .frame(width: 3, height: 36)

            // Time range
            VStack(alignment: .leading, spacing: 1) {
                Text(TimeFormatting.eventTime(entry.startTime))
                    .font(.caption2.weight(.medium).monospacedDigit())
                Text(TimeFormatting.eventTime(entry.endTime))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(width: 50, alignment: .leading)

            // Icon + title
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(entryColor)
                .frame(width: 16)

            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isCalendarEvent ? .secondary : .primary)
                .lineLimit(1)

            Spacer()

            // Duration
            Text("\(entry.durationMinutes)m")
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isCalendarEvent ? Color.secondary.opacity(0.04) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Goal Summary

private struct GoalSummaryRow: View {
    let schedule: DaySchedule
    let sessionTypeStore: SessionTypeStore

    var body: some View {
        let types = sessionTypeStore.orderedTypes.filter { $0.dailyGoalMinutes > 0 && $0.id != "lunch" }

        HStack(spacing: 12) {
            ForEach(types) { config in
                let planned = schedule.plannedMinutes(for: config.id)
                let goal = config.dailyGoalMinutes

                VStack(spacing: 2) {
                    HStack(spacing: 3) {
                        Image(systemName: config.icon)
                            .font(.system(size: 9))
                        Text("\(planned)/\(goal)m")
                            .font(.caption2.weight(.medium).monospacedDigit())
                    }
                    .foregroundStyle(planned >= goal ? .green : config.color)

                    Text(config.name)
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.secondary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Reusable Settings Button

private struct SettingsButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(isHovered ? Color.secondary.opacity(0.1) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
