import SwiftUI

struct DayPlanView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            // Header — spans full width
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
                SidebarToggleButton()
            }
            .padding(.horizontal, 40)
            .padding(.top, 40)
            .padding(.bottom, 16)

            Spacer()
            CenteredContent {
                VStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                    Text("Your day is in the sidebar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("Tap any session there to edit or start it.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20)
            }
            Spacer()
            Spacer()

            CenteredContent {
                if state.isAutoModeRunning {
                    AutoModeRunningFooter(state: state)
                } else {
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
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 40)
        }
        .frame(maxHeight: .infinity, alignment: .top)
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

// MARK: - Auto Mode Running Footer

private struct AutoModeRunningFooter: View {
    @Bindable var state: AppState

    private var statusText: String {
        if let event = state.waitingForEvent {
            let title = event.eventTitle ?? "your meeting"
            return "Waiting for \(title) until \(TimeFormatting.eventTime(event.endTime))"
        }
        return "Auto mode running"
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(.green)
                    .frame(width: 8, height: 8)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Button(role: .destructive) {
                state.stopAutoMode()
            } label: {
                Text("Stop Day")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
            }
            .buttonStyle(.bordered)
        }
    }
}

