#if os(macOS)
import SwiftUI

/// The morning: what kind of day it is, and the plan for it. The app's first
/// page each working day — it comes up when you sit down, or when you first
/// open Cadence, until the day is started or waved off.
///
/// The kind of day arrives already chosen, with a line saying why, so most
/// mornings are a glance and one press. Changing it redraws the plan on the
/// spot, since an office day plans differently from a home one.
///
/// The day starts when it's started here — at six if you're up at six — and
/// finishes when the ideal day says, unless you say otherwise for today.
struct MorningSheet: View {
    @Bindable var state: AppState
    @State private var choice: AppState.MorningChoice
    /// The on-device note for the current choice, once written.
    @State private var note: String?
    @State private var showsSkipped = false
    /// When today should finish, if not at the ideal day's end.
    @State private var endMinute: Int?
    private let guess: DayTypeInference.Guess
    private let isStarted: Bool

    init(state: AppState) {
        self.state = state
        let context = state.todayContext
        let guess = state.dayTypeGuess()
        self.guess = guess
        isStarted = context.startedAt != nil
        _endMinute = State(initialValue: isStarted ? context.endMinute : nil)
        _choice = State(initialValue: isStarted
            ? (context.isUnusual ? .different : AppState.MorningChoice(context.resolvedDayType))
            : AppState.MorningChoice(guess.dayType))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(isStarted ? "Today" : "Good morning")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .scalableTitle()
                Spacer(minLength: 8)
                IconButton(symbol: "arrow.clockwise", size: 18, box: 30) {
                    state.refreshCalendar()
                }
                .help("Check the calendar again")
                .accessibilityLabel("Refresh calendar")
                IconButton(symbol: "xmark", size: 20, box: 30) {
                    if isStarted { state.activePanel = nil } else { state.deferMorning() }
                }
                .padding(.trailing, -5)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 20)
            .sheetContentWidth()

            Rectangle().fill(Theme.divider).frame(height: 1)

            ScrollView {
                content
                    .padding(.horizontal, 24)
                    .padding(.vertical, 24)
                    .sheetContentWidth()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        // Fresh from the calendar's accounts every time it opens, so an event
        // added a minute ago is in the plan you're looking at.
        .onAppear { state.refreshCalendar() }
        // Written in the background, so the plan never waits on the model;
        // rewritten when the kind of day changes.
        .task(id: choice) {
            note = nil
            guard writesNote else { return }
            let facts = state.morningFacts(for: choice, plan: state.previewPlan(for: choice, endMinute: endMinute),
                                           endMinute: endMinute)
            note = try? await OnDeviceLanguage.morningNote(facts: facts)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SheetFooter(
                primaryLabel: isStarted ? "Update my day" : "Start my day",
                showArrow: true,
                cancelLabel: isStarted ? "Close" : "Not today",
                onCancel: { isStarted ? (state.activePanel = nil) : state.skipMorning() },
                onPrimary: { state.startDay(as: choice, endMinute: endMinute) }
            )
        }
    }

    /// Internal (not private) so snapshots can render it directly — the
    /// sheet's ScrollView draws blank under ImageRenderer.
    var content: some View {
        let plan = state.previewPlan(for: choice, endMinute: endMinute)
        return VStack(alignment: .leading, spacing: 0) {
            Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
                .padding(.bottom, 14)

            FlowLayout(spacing: 10) {
                ForEach(AppState.MorningChoice.allCases) { option in
                    choiceChip(option)
                }
            }
            .padding(.bottom, 10)
            Text(explanation)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
            finishRow
                .padding(.bottom, learnedLine == nil ? 24 : 8)
            if !isStarted, let oddDay = state.oddYesterday() {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Yesterday looked different from usual. Leave it out of what Lantern learns?")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        ChipButton(label: "Leave it out") { state.answerOddDay(oddDay, leaveOut: true) }
                        ChipButton(label: "It was normal") { state.answerOddDay(oddDay, leaveOut: false) }
                    }
                }
                .padding(12)
                .background(Theme.control)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .padding(.bottom, 20)
            }

            if writesNote, let note {
                Text(note)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 20)
            }
            if let learnedLine {
                Label(learnedLine, systemImage: "sparkles")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 24)
            }

            #if os(macOS)
            if isStarted && state.preferences.autopilotLevel.prompts {
                HStack(spacing: 10) {
                    Text(state.isPilotPaused()
                         ? "Autopilot is paused until \(TimeFormatting.compactClock(of: state.pilotPausedUntil ?? Date()))."
                         : "Autopilot: \(state.preferences.autopilotLevel.label.lowercased()).")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 8)
                    if state.isPilotPaused() {
                        ChipButton(label: "Resume") { state.resumePilot() }
                    } else {
                        PilotPauseMenu(state: state)
                    }
                }
                .padding(.bottom, 20)
            }
            #endif

            ForEach(plan.notes) { note in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.statusWarn)
                    Text(note.text)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 12)
            }

            skippedSection

            if plan.blocks.isEmpty {
                Text("Nothing left to plan today.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: DayLayout.listRowGap) {
                    ForEach(plan.blocks) { block in
                        if block.source == .calendar {
                            teachMenu(block)
                        } else {
                            row(block)
                        }
                    }
                }
            }

            // Under the plan, where it reads as the plan's last step: done
            // early, the rest just doesn't happen.
            if isStarted {
                ChipButton(label: "End my day") { state.endDay() }
                    .padding(.top, 24)
            }
        }
    }

    /// Why this choice: the guess's reason while the guess stands, and what
    /// each choice means once you've picked something else.
    private var explanation: String {
        switch choice {
        case .different:
            return "Planned around your calendar and nothing else, and left out of what Lantern learns."
        case .home, .office:
            if choice.dayType == guess.dayType, let reason = guess.reason { return reason + "." }
            let template = state.template(for: choice.dayType)
            return "Your \(choice.label.lowercased()), planned from now"
                + (template.sitStand ? ", with sit/stand." : ", without sit/stand.")
        }
    }

    /// When today finishes: the ideal day's end until you change it, and a
    /// way back to that once you have.
    private var finishRow: some View {
        let usual = state.template(for: choice.dayType).endMinute
        return FlowLayout(spacing: 10) {
            TimeOfDayField(caption: "Finish by", minute: Binding(
                get: { endMinute ?? usual },
                set: { endMinute = $0 == usual ? nil : $0 }
            ))
            .accessibilityLabel("Finish today by")
            if let endMinute, endMinute != usual {
                ChipButton(label: "Usual time, \(TimeFormatting.compactClock(minutesFromMidnight: usual))") {
                    self.endMinute = nil
                }
            }
        }
    }

    /// Today's events the plan leaves out, and why — collapsed to a line
    /// until asked, and each one teachable when its reason is only a guess.
    @ViewBuilder
    private var skippedSection: some View {
        let skipped = state.calendarService.skippedToday.filter { $0.end > Date() }
        if !skipped.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    showsSkipped.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showsSkipped ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                        Text("\(skipped.count) event\(skipped.count == 1 ? "" : "s") left out of the plan")
                            .font(.system(size: 15))
                    }
                    .foregroundStyle(Theme.textSecondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showsSkipped {
                    ForEach(skipped) { event in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: DayLayout.iconGap) {
                                Text(TimeFormatting.compactRange(from: event.start, to: event.end))
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(event.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if event.isTeachable {
                                    Menu {
                                        Section("Count “\(event.title)” as") {
                                            ForEach(CalendarEventKind.allCases.filter { $0 != .ignored }, id: \.self) { kind in
                                                Button(kind.label) {
                                                    state.calendarService.teach(kind, forTitle: event.title)
                                                    state.refreshPlan()
                                                }
                                            }
                                        }
                                    } label: {
                                        MenuChipLabel(text: "Count it")
                                    }
                                    .menuChipStyle()
                                }
                            }
                            Text(event.isTeachable ? event.reason
                                 : event.reason + " Change that in Settings → Calendar.")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(.bottom, 20)
        }
    }

    private var writesNote: Bool {
        state.preferences.writesMorningNote && OnDeviceLanguage.isAvailable
    }

    /// Today's focus length, when it's been learned rather than set.
    private var learnedLine: String? {
        guard choice != .different, state.preferences.learnsFromDays,
              !state.isKept(AppState.focusKey(choice.dayType), nil),
              let focus = state.learning(for: choice.dayType).focusMinutes,
              focus.value != state.preferences.focusBlockMinutes else { return nil }
        return focus.because + "."
    }

    private func choiceChip(_ option: AppState.MorningChoice) -> some View {
        let selected = choice == option
        return Button {
            choice = option
        } label: {
            Text(option.label)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(selected ? Theme.onFill : Theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(selected ? Theme.accent : Theme.control))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// A calendar event's row opens what it could be, so a wrong guess is put
    /// right once for every event with that title.
    private func teachMenu(_ block: PlannedBlock) -> some View {
        Menu {
            Section("Always treat “\(block.title)” as") {
                ForEach(CalendarEventKind.allCases, id: \.self) { kind in
                    Button {
                        state.calendarService.teach(kind, forTitle: block.title)
                    } label: {
                        if kind == block.eventKind {
                            Label(kind.label, systemImage: "checkmark")
                        } else {
                            Text(kind.label)
                        }
                    }
                }
            }
        } label: {
            row(block)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("What is this event?")
    }

    private func row(_ block: PlannedBlock) -> some View {
        let config = block.typeId.flatMap { state.sessionTypeStore.displayConfig(for: $0) }
        let isAway = block.eventKind?.isAway ?? false
        let icon = config?.icon ?? (isAway ? "mappin.and.ellipse" : "calendar")
        let color = config?.color ?? Theme.textSecondary
        return HStack(spacing: DayLayout.iconGap) {
            TypeIcon(symbol: icon, size: DayLayout.iconWidth)
                .foregroundStyle(color)
                .frame(width: DayLayout.iconWidth)
            Text(TimeFormatting.compactRange(from: block.start, to: block.end))
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 12)
            Text(block.source == .calendar ? "\(block.title) · \(block.eventKind?.label.lowercased() ?? "event")"
                 : block.title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }
}
#endif
