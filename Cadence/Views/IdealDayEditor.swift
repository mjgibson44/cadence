#if os(macOS)
import SwiftUI

/// Your ideal day as a short list: when it finishes, the few things with a
/// time of their own, and whether there's a standing desk — for each kind of
/// day. No start: the day starts whenever you start it.
/// Shared by Settings and the first-run flow.
///
/// A list rather than free text because the planner needs exact values, and
/// because it gives learning somewhere to land later: a row can say "you
/// usually go at 11:20" where a sentence would have to be rewritten.
struct IdealDayEditor: View {
    @Bindable var state: AppState
    @State private var dayType: DayType = .home
    @State private var isDescribing = false
    @State private var description = ""
    @State private var isReading = false
    /// The last fill-in: what it replaced, for Undo, and what it couldn't use.
    @State private var lastFill: (previous: DayTemplate, unused: [String])?
    @State private var readError: String?

    private static let lengths = [10, 15, 20, 30, 45, 60, 75, 90, 120]

    /// Off in the first-run flow, whose step before this one asks for both
    /// lengths already.
    var showsBlockLengths = true
    /// The first-run flow's cut: the day itself, without the stand-up switch
    /// (its Your rhythm step has sit/stand) or the learning, which only has
    /// something to say once there are days to learn from.
    var isFirstRun = false

    var body: some View {
        let template = state.template(for: dayType)
        VStack(alignment: .leading, spacing: SettingsLayout.groupSpacing) {
            SettingsGroup {
                // The day kinds and "Describe it instead…" on one line where
                // there's room, the button under them where there isn't.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        dayTypeChips
                        Spacer(minLength: 8)
                        describeButton
                    }
                    VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
                        dayTypeChips
                        describeButton
                    }
                }
                describePanel
                weekdayLine(template)
            }

            SettingsGroup {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(template.anchors) { anchor in
                        anchorRow(anchor, in: template)
                    }
                    // The day's end after the things in it, as it comes.
                    finishByLine(template)
                }
                // At the foot of the list it adds to, in the icon column's
                // indent so it lines up with the names above it.
                addMenu(template)
                    .padding(.leading, 28)
            }

            if !isFirstRun {
                SettingsGroup {
                    SettingsSubheading(title: "Rhythm")
                        // Further from the list than the groups are from each
                        // other, so the heading reads as starting something new.
                        .padding(.top, 18)
                    SettingToggle(label: "Sit / stand",
                                  help: "Stand-up prompts on this kind of day.",
                                  isOn: binding(\.sitStand))
                    if showsBlockLengths {
                        SettingStepper(
                            label: "Default focus length",
                            help: "Focus fills the rest of the day in blocks this long.",
                            value: Binding(get: { state.preferences.focusBlockMinutes },
                                           set: { state.preferences.focusBlockMinutes = $0 }),
                            range: PreferencesStore.Limits.blockMinutes
                        )
                        SettingStepper(
                            label: "Default break length",
                            help: "The break between focus blocks, on every kind of day.",
                            value: Binding(get: { state.preferences.breakBlockMinutes },
                                           set: { state.preferences.breakBlockMinutes = $0 }),
                            range: PreferencesStore.Limits.blockMinutes
                        )
                    }
                }

                learnedSection
            }
        }
    }

    /// The days of the week this kind of day is planned on, Monday first.
    /// Wraps under its label where the page is too narrow for one line.
    private func weekdayLine(_ template: DayTemplate) -> some View {
        let label = SettingLabel(
            text: "Apply day planner on",
            help: "The mornings this kind of day is planned. A day you leave out of both "
                + "gets no morning and no plan; a day in both is guessed from your calendar."
        )
        let days = HStack(spacing: 6) {
            ForEach(Self.weekOrder, id: \.self) { weekday in
                weekdayChip(weekday, isOn: template.weekdays.contains(weekday))
            }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                label
                Spacer(minLength: 8)
                days
            }
            VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
                label
                days
            }
        }
    }

    /// `Calendar` weekdays, Monday first, as the rest of the app runs the week.
    private static let weekOrder = [2, 3, 4, 5, 6, 7, 1]

    private func weekdayChip(_ weekday: Int, isOn: Bool) -> some View {
        let calendar = Calendar.current
        return Button {
            var days = state.template(for: dayType).weekdays
            if isOn { days.remove(weekday) } else { days.insert(weekday) }
            binding(\.weekdays).wrappedValue = days
        } label: {
            Text(calendar.veryShortWeekdaySymbols[weekday - 1])
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isOn ? Theme.onFill : Theme.textSecondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(isOn ? Theme.accent : Theme.control))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(calendar.weekdaySymbols[weekday - 1])
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var dayTypeChips: some View {
        HStack(spacing: 10) {
            ForEach(DayType.allCases) { type in
                dayTypeChip(type)
            }
        }
    }

    /// "Finish by" and its time — the foot of the list of timed things over
    /// it, its name in their name column so its time lines up with their
    /// "At" and "After …".
    private func finishByLine(_ template: DayTemplate) -> some View {
        let label = SettingLabel(
            text: "Finish by",
            help: "The plan runs from whenever you start until this time. "
                + "Change it for one day on the morning page."
                + (dayType == .home ? " Also when the idle reminder goes quiet." : "")
        )
        let time = TimeOfDayField(minute: binding(\.endMinute))
            .accessibilityLabel("Finish by")
        return HStack(spacing: 10) {
            finishIcon
            label
                .frame(width: Self.nameColumnWidth, alignment: .leading)
            time
            Spacer(minLength: 0)
        }
    }

    /// A flag in the anchors' icon column, so the day's end reads as the
    /// last of the list rather than a setting under it. Grey: it isn't a
    /// session of any type.
    private var finishIcon: some View {
        TypeIcon(symbol: "IconFlag", size: 16)
            .foregroundStyle(Theme.textSecondary)
            .frame(width: 18)
            .accessibilityHidden(true)
    }

    // MARK: - Editing

    private func binding<Value>(_ keyPath: WritableKeyPath<DayTemplate, Value>) -> Binding<Value> {
        Binding(
            get: { state.template(for: dayType)[keyPath: keyPath] },
            set: { value in
                var template = state.template(for: dayType)
                template[keyPath: keyPath] = value
                state.updateTemplate(template)
            }
        )
    }

    private func update(_ anchor: DayAnchor) {
        var template = state.template(for: dayType)
        guard let index = template.anchors.firstIndex(where: { $0.id == anchor.id }) else { return }
        template.anchors[index] = anchor
        state.updateTemplate(template)
    }

    private func remove(_ anchor: DayAnchor) {
        var template = state.template(for: dayType)
        template.anchors.removeAll { $0.id == anchor.id }
        // Anything that followed it now has a time of its own instead.
        for index in template.anchors.indices where template.anchors[index].timing == .after(anchorId: anchor.id) {
            template.anchors[index].timing = .at(minute: 12 * 60)
        }
        state.updateTemplate(template)
    }

    // MARK: - Describe it

    /// "Describe it instead…": a sentence in, the list filled in from it, on
    /// this device. The list is still what's saved — this only fills it — and
    /// anything the sentence said that the list can't hold is said back.
    @ViewBuilder
    private var describeButton: some View {
        if OnDeviceLanguage.isAvailable && !isDescribing {
            ChipButton(label: "Describe it instead…") {
                isDescribing = true
                readError = nil
            }
        }
    }

    /// The sentence being written, and what came of the last one.
    @ViewBuilder
    private var describePanel: some View {
        if OnDeviceLanguage.isAvailable {
            if isDescribing {
                TextEditor(text: $description)
                    .font(.system(size: 16))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(minHeight: 90)
                    .background(Theme.control)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("Describe your \(dayType.label.lowercased())")
                Text("Like: “I work out around 11, lunch after, and wrap up by 4:30.”")
                    .font(SettingsFont.detail)
                    .foregroundStyle(Theme.textTertiary)
                HStack(spacing: 8) {
                    ChipButton(label: isReading ? "Reading…" : "Fill in", prominent: true) { fill() }
                        .disabled(isReading || description.trimmingCharacters(in: .whitespaces).isEmpty)
                    ChipButton(label: "Cancel") { isDescribing = false }
                }
            }
            if let lastFill {
                Text("Filled in from your description."
                     + (lastFill.unused.isEmpty ? "" : " Couldn’t use: " + lastFill.unused.joined(separator: "; ") + "."))
                    .font(SettingsFont.detail)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ChipButton(label: "Undo") {
                    state.updateTemplate(lastFill.previous)
                    self.lastFill = nil
                }
            }
            if let readError {
                Text(readError)
                    .font(SettingsFont.detail)
                    .foregroundStyle(Theme.statusWarn)
            }
        }
    }

    private func fill() {
        isReading = true
        readError = nil
        let text = description
        let type = dayType
        Task { @MainActor in
            defer { isReading = false }
            do {
                let draft = try await OnDeviceLanguage.draft(from: text)
                let base = state.template(for: type)
                let result = draft.applied(to: base) { kind in
                    switch kind {
                    case .workout: state.sessionType(for: .workout)?.id
                    case .meal: state.sessionType(for: .meal)?.id
                    case .focus: state.sessionType(for: .focusHold)?.id
                    case .rest: state.nothingBreakTypeId
                    case .other: nil
                    }
                }
                state.updateTemplate(result.template)
                lastFill = (base, result.unused)
                isDescribing = false
            } catch {
                readError = "Couldn’t read that: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Learned

    private var learning: Learning {
        state.preferences.learnsFromDays ? state.learning(for: dayType) : .empty
    }

    private func learnedAnchor(_ anchor: DayAnchor) -> Finding<Int>? {
        guard case .at = anchor.timing, let finding = learning.anchorMinutes[anchor.id],
              !state.isKept(AppState.anchorKey(dayType, anchor.id), finding.value) else { return nil }
        return finding
    }

    /// What your days of this kind have shown: what the plan already does
    /// about it, each with a way back, and what it suggests you change.
    @ViewBuilder
    private var learnedSection: some View {
        let learning = learning
        VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
            SettingToggle(label: "Learn from my days",
                          help: "The plan adjusts to what you actually do on normal days of this kind — "
                              + "never from a “different” day.",
                          isOn: Binding(get: { state.preferences.learnsFromDays },
                                        set: { state.preferences.learnsFromDays = $0 }))

            let focusKey = AppState.focusKey(dayType)
            if let focus = learning.focusMinutes {
                if state.isKept(focusKey, nil) {
                    learnedNote("Using your own focus length, not the learned one.") {
                        ChipButton(label: "Learn it") { state.stopKeeping(focusKey) }
                    }
                } else {
                    learnedNote(focus.because + ".") {
                        ChipButton(label: "Keep mine") { state.keepMine(focusKey, over: focus.value) }
                    }
                }
            }

            if let sit = learning.sitAdjustment, !state.isHidden("posture") {
                let minutes = min(PreferencesStore.Limits.phaseMinutes.upperBound,
                                  max(PreferencesStore.Limits.phaseMinutes.lowerBound,
                                      state.preferences.sitMinutes + sit.value))
                learnedNote(sit.because + ".") {
                    ChipButton(label: "Sit \(minutes)m") {
                        state.preferences.sitMinutes = minutes
                        state.hideSuggestion("posture")
                    }
                    ChipButton(label: "Not now") { state.hideSuggestion("posture") }
                }
            }

            if let rest = learning.breakMinutes, !state.isHidden("breaks") {
                learnedNote(rest.because + ".") {
                    ChipButton(label: "\(rest.value)m breaks") {
                        state.preferences.breakBlockMinutes = rest.value
                        state.hideSuggestion("breaks")
                    }
                    ChipButton(label: "Not now") { state.hideSuggestion("breaks") }
                }
            }
        }
    }

    private func learnedNote<Buttons: View>(_ text: String,
                                            @ViewBuilder buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accent)
                Text(text)
                    .font(SettingsFont.detail)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowLayout(spacing: 8) { buttons() }
                .padding(.leading, 21)
        }
    }

    // MARK: - Rows

    private func dayTypeChip(_ type: DayType) -> some View {
        let selected = dayType == type
        return Button {
            dayType = type
        } label: {
            Text(type.label)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(selected ? Theme.onFill : Theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(selected ? Theme.accent : Theme.control))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// One anchor: all on a line where the page is wide enough — the name in
    /// a column of its own so the controls line up from row to row — and the
    /// controls under the name where it isn't.
    private func anchorRow(_ anchor: DayAnchor, in template: DayTemplate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    anchorIcon(anchor)
                    nameField(anchor)
                        .frame(width: Self.nameColumnWidth, alignment: .leading)
                    HStack(spacing: 8) { anchorControls(anchor, in: template) }
                    Spacer(minLength: 8)
                    removeButton(anchor)
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        anchorIcon(anchor)
                        nameField(anchor)
                        Spacer(minLength: 8)
                        removeButton(anchor)
                    }
                    FlowLayout(spacing: 8) { anchorControls(anchor, in: template) }
                        .padding(.leading, 28)
                }
            }
            if let finding = learnedAnchor(anchor) {
                learnedNote(finding.because + " — planning for \(TimeFormatting.compactClock(minutesFromMidnight: finding.value)).") {
                    ChipButton(label: "Keep mine") {
                        state.keepMine(AppState.anchorKey(dayType, anchor.id), over: finding.value)
                    }
                }
                .padding(.leading, 28)
            }
        }
    }

    /// Wide enough for "Workout" and "Wrap up" without crowding the controls.
    private static let nameColumnWidth: CGFloat = 110

    private func anchorIcon(_ anchor: DayAnchor) -> some View {
        let config = state.sessionTypeStore.displayConfig(for: anchor.typeId)
        return TypeIcon(symbol: config?.icon ?? "questionmark", size: 16)
            .foregroundStyle(config?.color ?? Theme.textSecondary)
            .frame(width: 18)
    }

    private func nameField(_ anchor: DayAnchor) -> some View {
        TextField("Name", text: Binding(
            get: { anchor.name },
            set: { var edited = anchor; edited.name = $0; update(edited) }
        ))
        .textFieldStyle(.plain)
        .font(SettingsFont.label)
        .foregroundStyle(Theme.textPrimary)
    }

    private func removeButton(_ anchor: DayAnchor) -> some View {
        IconButton(symbol: "xmark", size: 14, box: 24) { remove(anchor) }
            .accessibilityLabel("Remove \(anchor.name)")
    }

    /// When it happens, how long, and how far it may move.
    @ViewBuilder
    private func anchorControls(_ anchor: DayAnchor, in template: DayTemplate) -> some View {
        timingMenu(anchor, in: template)
        if case .at(let minute) = anchor.timing {
            TimeOfDayField(minute: Binding(
                get: { minute },
                set: { var edited = anchor; edited.timing = .at(minute: $0); update(edited) }
            ))
            .accessibilityLabel("\(anchor.name) time")
        }
        lengthMenu(anchor)
        if case .at = anchor.timing {
            flexibilityMenu(anchor)
        }
    }

    private func timingLabel(_ anchor: DayAnchor, in template: DayTemplate) -> String {
        switch anchor.timing {
        case .at: "At"
        case .atEnd: "End of day"
        case .after(let id): "After " + (template.anchors.first { $0.id == id }?.name ?? "…")
        }
    }

    private func timingMenu(_ anchor: DayAnchor, in template: DayTemplate) -> some View {
        Menu {
            Button("At a time") {
                var edited = anchor
                edited.timing = .at(minute: 12 * 60)
                update(edited)
            }
            ForEach(template.anchors.filter { $0.id != anchor.id }) { other in
                Button("After \(other.name)") {
                    var edited = anchor
                    edited.timing = .after(anchorId: other.id)
                    update(edited)
                }
            }
        } label: {
            MenuChipLabel(text: timingLabel(anchor, in: template))
        }
        .menuChipStyle()
        .accessibilityLabel("\(anchor.name) timing")
    }

    private func lengthMenu(_ anchor: DayAnchor) -> some View {
        Menu {
            ForEach(Self.lengths, id: \.self) { minutes in
                Button(TimeFormatting.durationLabel(minutes: minutes)) {
                    var edited = anchor
                    edited.minutes = minutes
                    update(edited)
                }
            }
        } label: {
            MenuChipLabel(text: TimeFormatting.durationLabel(minutes: anchor.minutes))
        }
        .menuChipStyle()
        .accessibilityLabel("\(anchor.name) length")
    }

    private func flexibilityMenu(_ anchor: DayAnchor) -> some View {
        Menu {
            ForEach(DayAnchor.Flexibility.allCases) { option in
                Button(option.label) {
                    var edited = anchor
                    edited.flexibility = option
                    update(edited)
                }
            }
        } label: {
            MenuChipLabel(text: anchor.flexibility.label)
        }
        .menuChipStyle()
        .accessibilityLabel("\(anchor.name) flexibility")
    }

    /// "Add" offers every session type; the new row starts at noon with the
    /// type's name, ready to be adjusted.
    private func addMenu(_ template: DayTemplate) -> some View {
        Menu {
            ForEach(state.sessionTypeStore.orderedTypes) { config in
                Button(config.name) {
                    var edited = state.template(for: dayType)
                    edited.anchors.append(DayAnchor(id: UUID().uuidString, name: config.name,
                                                    typeId: config.id, timing: .at(minute: 12 * 60),
                                                    minutes: 30, flexibility: .half))
                    state.updateTemplate(edited)
                }
            }
        } label: {
            MenuChipLabel(text: "Add something")
        }
        .menuChipStyle()
    }
}
#endif
