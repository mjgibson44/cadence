import SwiftUI

struct ActiveTimerView: View {
    @Bindable var state: AppState

    private var typeConfig: SessionTypeConfig? {
        guard let session = state.activeSession else { return nil }
        return state.sessionTypeStore.config(for: session.typeId)
    }

    private var categoryColor: Color {
        typeConfig?.color ?? .blue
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
            // Header: session label
            if let session = state.activeSession {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: typeConfig?.icon ?? "clock")
                            .foregroundColor(categoryColor)
                        Text("\(typeConfig?.name ?? "Session") Session")
                            .font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(.secondary)

                    Spacer()
                }
            }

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

            Spacer()

            // Sit/Stand indicator
            if typeConfig?.sitStandEnabled == true {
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
            if state.isAutoModeRunning {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    Button {
                        if state.timerEngine.isPaused {
                            state.resumeSession()
                        } else {
                            state.pauseSession()
                        }
                    } label: {
                        Text(state.timerEngine.isPaused ? "Resume" : "Pause")
                            .font(.system(.body, design: .rounded, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        state.endSessionEarly()
                    } label: {
                        Text("Skip")
                            .font(.system(.body, design: .rounded, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        state.stopAutoMode()
                    } label: {
                        Text("Stop Auto")
                            .font(.system(.body, design: .rounded, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    Button {
                        state.showExtendScreen()
                    } label: {
                        Text("Extend")
                            .font(.system(.body, design: .rounded, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        state.endSessionEarly()
                    } label: {
                        Text("End")
                            .font(.system(.body, design: .rounded, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(40)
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

            // 00:00 countdown
            Text("00:00")
                .font(.system(size: Constants.UI.countdownFontSize, weight: .light, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.secondary)

            // Elapsed time
            if let session = state.activeSession {
                Text("\(TimeFormatting.shortDuration(session.totalDuration)) elapsed")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            // Full progress bar
            ProgressView(value: 1.0)
                .tint(categoryColor)

            Spacer()

            // Auto mode: show what's next
            if state.isAutoModeRunning, let schedule = state.daySchedule {
                let upcoming = schedule.entries.dropFirst(schedule.currentIndex + 1).first
                if let next = upcoming, next.source == .generated {
                    let nextConfig = state.sessionTypeStore.config(for: next.typeId)
                    HStack(spacing: 6) {
                        Text("Next up:")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Image(systemName: nextConfig?.icon ?? "clock")
                            .font(.subheadline)
                            .foregroundStyle(nextConfig?.color ?? .blue)
                        Text("\(nextConfig?.name ?? next.typeId.capitalized) (\(next.durationMinutes)m)")
                            .font(.subheadline.weight(.medium))
                    }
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

                        Button(role: .destructive) {
                            state.stopAutoMode()
                        } label: {
                            Text("Stop Auto")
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
