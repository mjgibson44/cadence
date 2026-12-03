import SwiftUI

/// The Mac's second column, beside the single page: what's happening now.
/// The running session large, with its controls — or with nothing running,
/// what the plan has next and a way to start it — then the rest of today's
/// plan, today's habits to tick, and a quick start for each session type.
/// Whatever needs an answer sits at its head.
struct NowPanel: View {
    @Bindable var state: AppState

    var body: some View {
        ScrollView {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let now = context.date
                VStack(alignment: .leading, spacing: 28) {
                    DayPromptBanners(state: state)
                    nowSection(now)
                    planSection(now)
                    habitSection(now)
                    quickStart
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .scrollIndicators(.hidden)
        .background(Theme.surface)
    }

    // MARK: - Now

    @ViewBuilder
    private func nowSection(_ now: Date) -> some View {
        if let session = state.activeSession,
           let config = state.sessionTypeStore.config(for: session.typeId) {
            NowSessionCard(state: state, session: session, config: config)
        } else if state.showsElsewhereRow(now: now) {
            ElsewhereRow(state: state)
        } else {
            NextUpCard(state: state, now: now)
        }
    }

    // MARK: - The rest of the plan

    @ViewBuilder
    private func planSection(_ now: Date) -> some View {
        let blocks = Array(state.upcomingPlan(now: now).dropFirst(state.activeSession == nil ? 1 : 0))
        if !blocks.isEmpty {
            section("Later today") {
                VStack(spacing: 2) {
                    ForEach(blocks) { block in
                        PlanRow(state: state, block: block, now: now)
                    }
                }
            }
        }
    }

    // MARK: - Habits

    @ViewBuilder
    private func habitSection(_ now: Date) -> some View {
        let habits = state.preferences.habitsEnabled ? state.habitStore.enabledHabits : []
        if !habits.isEmpty {
            let key = DayKey.key(for: now)
            let kept = habits.filter { state.habitStore.isCompleted($0.id, on: key) }.count
            section("Habits", trailing: "\(kept) of \(habits.count)") {
                VStack(spacing: 2) {
                    ForEach(habits) { habit in
                        let isOn = state.habitStore.isCompleted(habit.id, on: key)
                        Button {
                            state.habitStore.setCompleted(!isOn, habitId: habit.id, on: key)
                        } label: {
                            HStack(spacing: 12) {
                                TypeIcon(symbol: habit.icon, size: 15)
                                    .foregroundStyle(habit.color)
                                    .frame(width: 20)
                                Text(habit.name)
                                    .font(.system(size: 15))
                                    .foregroundStyle(isOn ? Theme.textPrimary : Theme.textSecondary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                HabitTick(isOn: isOn, color: habit.color, size: 22, outlined: false)
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(NowRowStyle())
                    }
                }
            }
        }
    }

    // MARK: - Quick start

    @ViewBuilder
    private var quickStart: some View {
        let types = Array(state.sessionTypeStore.orderedTypes.prefix(8))
        if state.preferences.sessionsEnabled, !types.isEmpty {
            section(state.activeSession == nil ? "Start" : "Switch to") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                    ForEach(types) { config in
                        Button {
                            state.startQuickSession(config)
                        } label: {
                            HStack(spacing: 8) {
                                TypeIcon(symbol: config.icon, size: 14)
                                    .foregroundStyle(config.color)
                                Text(config.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 38)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.chip))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, trailing: String? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            content()
        }
    }
}

/// A row that lights up under the pointer.
private struct NowRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        NowRowBody(configuration: configuration)
    }

    private struct NowRowBody: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 10)
                    .fill(configuration.isPressed ? Theme.chipPressed : isHovered ? Theme.chip : .clear))
                .onHover { isHovered = $0 }
        }
    }
}

/// The running session, large: its type, the clock, how far it's got, and
/// the same controls the bar and the session page carry.
private struct NowSessionCard: View {
    @Bindable var state: AppState
    let session: Session
    let config: SessionTypeConfig

    var body: some View {
        // Reading `remaining` ties the card to the timer's tick.
        let _ = state.timerEngine.remaining
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(config.color)
                    .frame(width: 44, height: 44)
                    .overlay {
                        TypeIcon(symbol: config.icon, size: 22)
                            .foregroundStyle(Theme.onFill)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Now")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(config.name)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
            }
            Text(sessionClockText(state: state, session: session))
                .font(.system(size: 64, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(state.isInOvertime ? config.color : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.top, 18)
            Text(state.isInOvertime
                 ? "over by \(max(1, Int(session.overtime / 60)))m"
                 : "until " + TimeFormatting.compactClock(of: session.targetEndDate))
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
            SessionProgressBar(fraction: state.isInOvertime ? 1 : session.progress,
                               color: config.color, height: 12)
                .padding(.top, 16)
            FlowLayout(spacing: 8) { sessionControlChips(state: state, config: config) }
                .padding(.top, 18)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card))
    }
}

/// Nothing running: what the plan has under way or next, with a button to
/// start it — or, with no plan yet, a way to make one. The next meeting on
/// the calendar under it.
private struct NextUpCard: View {
    @Bindable var state: AppState
    let now: Date

    var body: some View {
        let block = state.upcomingPlan(now: now).first
        VStack(alignment: .leading, spacing: 14) {
            if let block {
                let config = block.typeId.flatMap { state.sessionTypeStore.config(for: $0) }
                let isUnderWay = block.start <= now
                Text(isUnderWay ? "Planned now" : "Up next · in \(TimeFormatting.durationLabel(minutes: max(1, Int(block.start.timeIntervalSince(now) / 60))))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(config?.color ?? Theme.chip)
                        .frame(width: 44, height: 44)
                        .overlay {
                            TypeIcon(symbol: config?.icon ?? "calendar", size: 22)
                                .foregroundStyle(config == nil ? Theme.textSecondary : Theme.onFill)
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(block.title)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text("\(TimeFormatting.compactClock(of: block.start)) – \(TimeFormatting.compactClock(of: block.end))")
                            .font(.system(size: 15))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                if let config {
                    let minutes = max(5, Int(block.end.timeIntervalSince(max(now, block.start)) / 60))
                    Button {
                        state.selectedTypeId = config.id
                        state.selectPreset(minutes)
                        state.startSession()
                    } label: {
                        Text(isUnderWay ? "Start \(config.name) · \(TimeFormatting.durationLabel(minutes: minutes))"
                                        : "Start \(config.name) now")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.onFill)
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(Capsule().fill(Theme.accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Nothing running")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(state.todayPlan == nil
                     ? "Plan the day and what's next shows here."
                     : "Nothing else planned today.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                if state.todayPlan == nil {
                    Button {
                        state.activePanel = .morning
                    } label: {
                        Text("Plan the day")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.onFill)
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(Capsule().fill(Theme.accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let event = state.calendarService.nextEvent, event.startDate > now,
               Calendar.current.isDate(event.startDate, inSameDayAs: now) {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .foregroundStyle(Theme.textTertiary)
                    Text("\(event.title ?? "Event") at \(TimeFormatting.compactClock(of: event.startDate))")
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                .font(.system(size: 14))
                .padding(.top, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card))
    }
}

/// One block still to come: when, its type's colour, what, and how long.
private struct PlanRow: View {
    let state: AppState
    let block: PlannedBlock
    let now: Date

    var body: some View {
        let config = block.typeId.flatMap { state.sessionTypeStore.config(for: $0) }
        HStack(spacing: 12) {
            Text(TimeFormatting.compactClock(of: block.start))
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 56, alignment: .leading)
            RoundedRectangle(cornerRadius: 2)
                .fill(config?.color ?? Theme.textTertiary)
                .frame(width: 4, height: 22)
            Text(block.title)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(TimeFormatting.durationLabel(minutes: block.minutes))
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
    }
}
