import SwiftUI

struct StartingView: View {
    @Bindable var state: AppState

    var body: some View {
        if state.autoModeEnabled {
            DayPlanView(state: state)
        } else {
            manualView
        }
    }

    private var manualView: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("New Session Details")
                    .font(.title3.weight(.semibold))

                Spacer()

                SettingsButton {
                    state.currentScreen = .settings
                }
            }
            .padding(.bottom, 24)

            // Timing & session type
            VStack(spacing: 28) {
            // Timing section
            VStack(alignment: .leading, spacing: 6) {
                Text("Timing")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(Constants.Duration.sessionPresets, id: \.self) { minutes in
                        DurationButton(
                            minutes: minutes,
                            isSelected: state.durationMinutes == minutes
                        ) {
                            state.selectPreset(minutes)
                        }
                    }
                }

                HStack(spacing: 6) {
                    CustomDurationInput(
                        text: $state.customText,
                        isActive: state.durationMinutes == nil && !state.isUntilTimeActive && !state.isUntilNextEventActive && !state.isUntilEndOfEventActive
                    ) {
                        state.enterCustom()
                    }
                    UntilTimeInput(
                        untilTime: $state.untilTime,
                        isActive: state.isUntilTimeActive
                    ) {
                        state.enterUntilTime()
                    }
                }

                if let event = state.calendarService.nextEvent,
                   let minutesUntil = state.calendarService.minutesUntilNextEvent {
                    NextEventInput(
                        icon: "calendar",
                        label: "Until start of",
                        eventTitle: event.title ?? "Upcoming Event",
                        minutesUntil: minutesUntil,
                        eventTime: TimeFormatting.eventTime(event.startDate),
                        isActive: state.isUntilNextEventActive
                    ) {
                        state.enterUntilNextEvent()
                    }
                }

                if let event = state.calendarService.untilEndOfEvent,
                   let minutesUntil = state.calendarService.minutesUntilEndOfEvent {
                    NextEventInput(
                        icon: "calendar.badge.clock",
                        label: "Until end of",
                        eventTitle: event.title ?? "Current Event",
                        minutesUntil: minutesUntil,
                        eventTime: TimeFormatting.eventTime(event.endDate),
                        isActive: state.isUntilEndOfEventActive
                    ) {
                        state.enterUntilEndOfEvent()
                    }
                }
            }

            // Session type section
            VStack(alignment: .leading, spacing: 6) {
                Text("Session Type")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(state.sessionTypeStore.orderedTypes) { config in
                        SessionTypeButton(
                            config: config,
                            isSelected: state.selectedTypeId == config.id
                        ) {
                            state.selectedTypeId = config.id
                        }
                    }
                }
            }

            }

            Spacer()

            // Start Session button
            Button {
                state.startSession()
            } label: {
                Text("Start Session")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
            }
            .buttonStyle(.borderedProminent)
            .disabled(state.resolvedDuration() <= 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(40)
        .onAppear {
            state.onAppear()
        }
    }
}

// MARK: - Supporting Views

struct NextEventInput: View {
    let icon: String
    let label: String
    let eventTitle: String
    let minutesUntil: Int
    let eventTime: String
    let isActive: Bool
    let onActivate: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onActivate) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(.body, design: .rounded, weight: .regular))
                    .foregroundStyle(isActive ? Color.accentColor.opacity(0.7) : .secondary)
                Text(label)
                    .font(.system(.body, design: .rounded, weight: .regular))
                    .foregroundStyle(isActive ? Color.accentColor.opacity(0.7) : .secondary)
                    .layoutPriority(1)
                Text(eventTitle)
                    .font(.system(.body, design: .rounded, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Text("\(TimeFormatting.durationLabel(minutes: minutesUntil))")
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(isActive ? Color.accentColor.opacity(0.7) : .secondary)
                Text("\u{00B7}")
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(isActive ? Color.accentColor.opacity(0.7) : .secondary)
                Text(eventTime)
                    .font(.system(.caption, design: .rounded, weight: .medium))
                    .foregroundStyle(isActive ? Color.accentColor.opacity(0.7) : .secondary)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .frame(height: Constants.UI.durationButtonHeight)
            .background(isActive ? Color.accentColor.opacity(0.2) : isHovered ? Color.secondary.opacity(0.15) : Color(nsColor: .controlBackgroundColor))
            .foregroundColor(isActive ? .accentColor : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isActive ? Color.accentColor.opacity(0.4) : Color.secondary.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct SessionTypeButton: View {
    let config: SessionTypeConfig
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Image(systemName: config.icon)
                    .font(.system(.body, design: .rounded, weight: .medium))
                Text(config.name)
                    .font(.system(.body, design: .rounded, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .frame(height: Constants.UI.durationButtonHeight)
            .background(isSelected ? Color.accentColor.opacity(0.2) : isHovered ? Color.secondary.opacity(0.15) : Color(nsColor: .controlBackgroundColor))
            .foregroundColor(isSelected ? .accentColor : .secondary)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.4) : Color.secondary.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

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
