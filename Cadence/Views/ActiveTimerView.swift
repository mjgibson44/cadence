import SwiftUI

struct ActiveTimerView: View {
    @Bindable var state: AppState

    private var typeConfig: SessionTypeConfig? {
        guard let session = state.activeSession else { return nil }
        return state.sessionTypeStore.config(for: session.typeId)
    }

    private var isMeeting: Bool {
        state.activeSession?.typeId == "meeting"
    }

    private var meetingTitle: String {
        state.waitingForEvent?.eventTitle ?? "Meeting"
    }

    private var headerIcon: String {
        if isMeeting { return "calendar" }
        return typeConfig?.icon ?? "clock"
    }

    private var headerLabel: String {
        if isMeeting { return meetingTitle }
        return "\(typeConfig?.name ?? "Session") Session"
    }

    private var categoryColor: Color {
        if isMeeting { return .secondary }
        return typeConfig?.color ?? .blue
    }

    var body: some View {
        if state.isExtending {
            extendingView
        } else if state.isSessionComplete {
            completedView
        } else {
            normalView
        }
    }

    // MARK: - Normal (active timer)

    private var normalView: some View {
        VStack(spacing: 16) {
            // Header: spans the full width.
            if state.activeSession != nil {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: headerIcon)
                            .foregroundColor(categoryColor)
                        Text(headerLabel)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)

                    Spacer()

                    SettingsButton {
                        state.currentScreen = .settings
                    }
                    SidebarToggleButton()
                }
                .padding(.horizontal, 40)
                .padding(.top, 40)
            }

            CenteredContent {
            VStack(spacing: 16) {

            Spacer()

            // Main countdown
            CountdownDisplay(
                remaining: state.timerEngine.remaining,
                color: categoryColor
            )

            // Elapsed time + end time
            if let session = state.activeSession {
                HStack(spacing: 8) {
                    Text("\(TimeFormatting.shortDuration(session.elapsed)) elapsed")
                    Text("\u{00B7}")
                    Text("ends \(TimeFormatting.eventTime(session.targetEndDate))")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            // Progress bar
            if let session = state.activeSession {
                ProgressView(value: session.progress)
                    .tint(categoryColor)
            }

            Button {
                state.addFiveMinutes()
            } label: {
                Label("+5 min", systemImage: "plus.circle")
                    .font(.subheadline)
            }
            .buttonStyle(.bordered)

            if state.isAutoModeRunning, let session = state.activeSession, !isMeeting {
                SessionSwitcherRow(state: state, currentTypeId: session.typeId)
            }

            Spacer()

            // Sit/Stand indicator (active during focus sessions and meetings)
            if typeConfig?.sitStandEnabled == true || isMeeting {
                SitStandIndicator(manager: state.sitStandManager) {
                    state.sitStandManager.toggle()
                }
            }

            // Next event banner
            NextEventBanner(calendarService: state.calendarService)

            // Auto mode: next up banner
            if state.isAutoModeRunning, let schedule = state.daySchedule {
                let upcoming = schedule.entries.dropFirst(schedule.currentIndex + 1).first
                if let next = upcoming, next.source == .generated {
                    let nextConfig = state.sessionTypeStore.config(for: next.typeId)
                    HStack(spacing: 6) {
                        Text("Next up:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Image(systemName: nextConfig?.icon ?? "clock")
                            .font(.caption)
                            .foregroundStyle(nextConfig?.color ?? .blue)
                        Text("\(nextConfig?.name ?? next.typeId.capitalized) (\(next.durationMinutes)m)")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 12)
                    .background(Color.secondary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }

            // Bottom actions
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                Button {
                    state.takeBreak()
                } label: {
                    Text("Take a Break")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    state.endSession()
                } label: {
                    Text("End Session")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                }
                .buttonStyle(.bordered)
            }
            }
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 40)
        }
    }

    // MARK: - Completed (inline banner)

    private var completedView: some View {
        VStack(spacing: 16) {
            // Green checkmark banner
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.green)
                Text("Session Complete")
                    .font(.headline)
            }

            Spacer()

            // Overtime counter — keeps climbing while this finished session
            // stays active, so you can see how far past the plan you've run.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let overtime = state.activeSession?.overtime ?? 0
                VStack(spacing: 6) {
                    Text(overtime > 0 ? "+\(TimeFormatting.mmss(overtime))" : "00:00")
                        .font(.system(size: Constants.UI.countdownFontSize, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(overtime > 0 ? .orange : .secondary)

                    if let session = state.activeSession {
                        Text(overtime > 0
                             ? "\(TimeFormatting.shortDuration(session.totalDuration)) planned · running over"
                             : "\(TimeFormatting.shortDuration(session.totalDuration)) elapsed")
                            .font(.subheadline)
                            .foregroundStyle(overtime > 0 ? .orange : .secondary)
                    }
                }
            }

            // Full progress bar
            ProgressView(value: 1.0)
                .tint(categoryColor)

            Spacer()

            // Auto mode: show what's next
            if state.isAutoModeRunning, let schedule = state.daySchedule {
                let upcoming = schedule.entries.dropFirst(schedule.currentIndex + 1).first
                if let next = upcoming {
                    NextSessionCard(
                        entry: next,
                        config: state.sessionTypeStore.config(for: next.typeId)
                    )
                    .padding(.bottom, 4)
                }

                VStack(spacing: 8) {
                    Button {
                        state.dismissCompletion()
                    } label: {
                        Text(upcoming != nil ? "Start Next" : "Finish Day")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                    }
                    .buttonStyle(.borderedProminent)

                    HStack(spacing: 8) {
                        Button {
                            state.showExtendScreen()
                        } label: {
                            Text("Extend")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            state.dismissCompletionToManual()
                        } label: {
                            Text("New Session")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } else {
                // Normal mode bottom actions
                VStack(spacing: 8) {
                    Button {
                        state.showExtendScreen()
                    } label: {
                        Text("Extend")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(role: .destructive) {
                        state.dismissCompletion()
                    } label: {
                        Text("End")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(40)
    }

    // MARK: - Extending (inline duration picker)

    private var extendingView: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Extend Session")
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

            Spacer()

            VStack(spacing: 8) {
                Button {
                    state.extendSession()
                } label: {
                    Text("Extend Session")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                }
                .buttonStyle(.borderedProminent)
                .disabled(state.resolvedDuration() <= 0)

                Button(role: .destructive) {
                    state.cancelExtension()
                } label: {
                    Text("End Session")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(40)
    }
}

// MARK: - Next session card (shown on the completion screen)

private struct NextSessionCard: View {
    let entry: ScheduleEntry
    let config: SessionTypeConfig?

    private var isCalendarEvent: Bool { entry.source == .calendarEvent }

    private var accentColor: Color {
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
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(accentColor)
                .frame(width: 3, height: 40)

            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(accentColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text("Next up")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(TimeFormatting.eventTime(entry.startTime))
                    .font(.subheadline.weight(.medium).monospacedDigit())
                Text(TimeFormatting.durationLabel(minutes: entry.durationMinutes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(accentColor.opacity(0.08))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(accentColor.opacity(0.25), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Session switcher (auto mode)

private struct SessionSwitcherRow: View {
    @Bindable var state: AppState
    let currentTypeId: String

    var body: some View {
        let others = state.sessionTypeStore.orderedTypes.filter { $0.id != currentTypeId }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Switch to")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(others) { config in
                            Button {
                                state.switchSession(to: config.id)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: config.icon)
                                        .font(.caption2)
                                        .foregroundStyle(config.color)
                                    Text(config.name)
                                        .font(.caption.weight(.medium))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.secondary.opacity(0.08))
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
