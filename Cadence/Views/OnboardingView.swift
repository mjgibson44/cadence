import SwiftUI

/// The first run: a splash, then a handful of steps that set up the things
/// Cadence would otherwise have to guess, and a way out of all of them.
///
/// Every step is skippable and every field already holds the value the app
/// would have used anyway, so the flow is an offer to look at the defaults
/// rather than a form standing between you and the app. Skipping is not a
/// deferral either — the flow doesn't come back, because Settings holds the
/// same controls and is where you'd look for them later.
///
/// Each control writes through as you touch it, exactly as Settings does.
/// That means backing out of a step keeps what you changed in it, and that
/// "Skip" means "stop asking", not "undo".
struct OnboardingView: View {
    @Bindable var state: AppState
    /// Which step to open on. Always the first in the app; the snapshot tests
    /// use it to render the others, which a ScrollView would otherwise hide
    /// from `ImageRenderer`.
    var initialStep: Step = .welcome

    @State private var pagedIndex: Int?
    private var stepIndex: Int {
        pagedIndex ?? (steps.firstIndex(of: initialStep) ?? 0)
    }

    /// The steps this platform has, for the parts of Lantern in use. The
    /// idle reminder needs to know whether you're at the computer, which only
    /// the Mac can answer, and only the Mac plans the day, so the phone never
    /// offers to set up either. A part switched off on the first step takes
    /// its steps with it — they appear again if it's switched back on.
    private var steps: [Step] {
        let features = state.preferences
        return Step.allCases.filter { step in
            switch step {
            case .types, .rhythm: features.sessionsEnabled
            case .habits: features.habitsEnabled
            case .reminders:
                #if os(macOS)
                features.sessionsEnabled
                #else
                false
                #endif
            case .idealDay:
                #if os(macOS)
                features.plansDay
                #else
                false
                #endif
            case .welcome, .features, .calendars, .ready: true
            }
        }
    }

    private var step: Step { steps[min(stepIndex, steps.count - 1)] }
    private var isLast: Bool { stepIndex == steps.count - 1 }

    enum Step: String, CaseIterable {
        case welcome
        case features
        case types
        case rhythm
        case idealDay
        case habits
        case calendars
        case reminders
        case ready
    }

    var body: some View {
        if step == .welcome {
            OnboardingSplash(onStart: advance)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The light's own black, so its edge fades into the page
                // instead of showing as a disc on the app's grey.
                .background(SplashLight.pageColor)
        } else {
            stepPage
        }
    }

    private var stepPage: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.divider).frame(height: 1)
            ScrollView {
                OnboardingStepBody(state: state, step: step)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 24)
                    .sheetContentWidth()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SheetFooter(
                primaryLabel: isLast ? "Start Using Lantern" : "Continue",
                showArrow: !isLast,
                cancelLabel: "Back",
                onCancel: back,
                onPrimary: { isLast ? state.finishOnboarding() : advance() }
            )
        }
    }

    private func advance() {
        withAnimation(.easeInOut(duration: 0.18)) {
            pagedIndex = min(stepIndex + 1, steps.count - 1)
        }
    }

    private func back() {
        withAnimation(.easeInOut(duration: 0.18)) {
            pagedIndex = max(stepIndex - 1, 0)
        }
    }

    // MARK: - Chrome

    /// How far through you are, and the way out. The bars are the same
    /// squares-on-a-field the rest of the app is drawn from, filled as you
    /// pass them rather than animated.
    /// The splash in front isn't counted: it's the door, not a step.
    private var header: some View {
        let counted = steps.count - 1
        let current = stepIndex
        return HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(1..<steps.count, id: \.self) { index in
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(index <= current ? Theme.accent : Theme.chip)
                        .frame(width: 22, height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(current) of \(counted)")
            Spacer(minLength: 8)
            Button("Skip") { state.finishOnboarding() }
                .buttonStyle(.plain)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 24)
        .frame(height: DateNavBar.height)
        .sheetContentWidth()
    }
}

/// One step's words and controls, outside the ScrollView the flow wraps them
/// in — which is what lets a snapshot render them at all.
struct OnboardingStepBody: View {
    @Bindable var state: AppState
    let step: OnboardingView.Step

    var body: some View {
        // The splash carries its own name and line; it has no heading.
        if step == .welcome {
            content
        } else {
            VStack(alignment: .leading, spacing: 24) {
                heading
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: String {
        switch step {
        case .welcome: "Lantern"
        case .features: "What do you want to use?"
        case .types: "What do you spend time on?"
        case .rhythm: "Your rhythm"
        case .idealDay: "Your ideal day"
        case .habits: "Daily habits"
        case .calendars: "Your calendars"
        case .reminders: "Reminders"
        case .ready: "You’re set"
        }
    }

    #if os(macOS)
    private static let calendarsSubtitle = "Say what each calendar is for, so Lantern can tell a meeting "
        + "from a dentist appointment and plan around both."
    #else
    private static let calendarsSubtitle = "Say what each calendar is for, so Lantern can tell a meeting "
        + "from a dentist appointment."
    #endif

    private var subtitle: String {
        switch step {
        case .welcome:
            "Time your work in sessions, keep up the habits you care about, and see "
                + "the shape of a day, a week, a month and a year."
        case .features:
            "Lantern is a few things in one. Keep the parts you want — the rest "
                + "stay out of your way, and you can switch them back on in Settings."
        case .types:
            "Sessions are one of these types. Rename them, recolour them, give each "
                + "one a daily goal, and say which ask how it went and which keep you "
                + "moving between sitting and standing — or leave them as they are."
        case .rhythm:
            "How long a block of work runs, how long a break does, and what "
                + "Lantern suggests next."
        case .idealDay:
            "Optional. When your day starts and ends, and the few things with a time "
                + "of their own. Each morning Lantern plans the day from this and your calendar."
        case .habits:
            "The things you want to tick off each day. They show up on every page "
                + "next to your sessions."
        case .calendars:
            Self.calendarsSubtitle
        case .reminders:
            "Lantern can tell when you’re at the computer without a session running."
        case .ready:
            "Everything here lives in Settings too, so nothing you’ve chosen is "
                + "fixed. Here’s where you landed."
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: OnboardingSplash(onStart: {})
        case .features: FeatureToggles(preferences: state.preferences, isProminent: true)
        case .types: typesStep
        case .rhythm: rhythmStep
        case .idealDay:
            #if os(macOS)
            IdealDayEditor(state: state, showsBlockLengths: false)
            #else
            EmptyView()
            #endif
        case .habits: habitsStep
        case .calendars: calendarsStep
        case .reminders: remindersStep
        case .ready: readyStep
        }
    }

    // MARK: - Session types

    private var typesStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(state.sessionTypeStore.orderedTypes) { config in
                typeRow(config)
                    .padding(.vertical, 16)
                Rectangle().fill(Theme.divider).frame(height: 1)
            }
            HStack {
                ChipButton(label: "Add Session Type") { state.sessionTypeStore.addType() }
                Spacer(minLength: 0)
            }
            .padding(.top, 18)

            sitStandClock
                .padding(.top, 32)
        }
    }

    /// Everything a type has to say, under its name: the goal, and the two
    /// things it can switch on — the prompt when it ends, and the sit/stand
    /// clock while it runs. Two lines and more rather than one: a phone has
    /// nowhere to put them all beside the name, and they read better under
    /// the name they belong to anyway.
    private func typeRow(_ config: SessionTypeConfig) -> some View {
        func binding<Value>(_ keyPath: WritableKeyPath<SessionTypeConfig, Value>) -> Binding<Value> {
            Binding(
                get: { config[keyPath: keyPath] },
                set: { value in
                    var updated = config
                    updated[keyPath: keyPath] = value
                    state.sessionTypeStore.update(updated)
                }
            )
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                StylePicker(icon: config.icon, colorName: config.colorName, onChange: { icon, color in
                    var updated = config
                    updated.icon = icon
                    updated.colorName = color
                    state.sessionTypeStore.update(updated)
                }, box: 30, iconSize: 18)
                TextField("Name", text: binding(\.name))
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", size: 14, box: 24) {
                    state.sessionTypeStore.delete(id: config.id)
                }
                .accessibilityLabel("Remove \(config.name)")
            }
            VStack(alignment: .leading, spacing: 14) {
                SettingStepper(
                    label: "Daily goal",
                    value: binding(\.dailyGoalMinutes),
                    range: 0...600,
                    step: 15,
                    format: { $0 == 0 ? "None" : TimeFormatting.durationLabel(minutes: $0) }
                )
                SettingToggle(label: "Ask how it went", isOn: binding(\.reflectionEnabled),
                              tint: config.color)
                SettingToggle(label: "Sit/stand clock", isOn: binding(\.sitStandEnabled),
                              tint: config.color)
            }
            .padding(.leading, 40)
        }
    }

    /// How long each half of the sit/stand clock runs — for the types above
    /// that run it, so it's asked about here rather than a step later.
    @ViewBuilder
    private var sitStandClock: some View {
        @Bindable var prefs = state.preferences
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Sit/stand clock")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Runs across the whole day, not per session, while a type above "
                     + "that uses it is running.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SettingStepper(
                label: "Sit for",
                value: $prefs.sitMinutes,
                range: PreferencesStore.Limits.phaseMinutes
            )
            SettingStepper(
                label: "Stand for",
                value: $prefs.standMinutes,
                range: PreferencesStore.Limits.phaseMinutes
            )
        }
    }

    // MARK: - Rhythm

    @ViewBuilder
    private var rhythmStep: some View {
        @Bindable var prefs = state.preferences
        VStack(alignment: .leading, spacing: 22) {
            SettingStepper(
                label: "Focus block",
                detail: "How long a suggested stretch of focused work runs.",
                value: $prefs.focusBlockMinutes,
                range: PreferencesStore.Limits.blockMinutes
            )
            SettingStepper(
                label: "Break",
                value: $prefs.breakBlockMinutes,
                range: PreferencesStore.Limits.blockMinutes
            )
            SettingToggle(
                label: "Suggest what to do next",
                detail: "Lantern alternates focus and breaks, leaning toward whichever "
                    + "type is furthest from its daily goal.",
                isOn: $prefs.suggestionsEnabled
            )
            SettingToggle(
                label: "Work around my calendar",
                detail: "Shortens a suggestion so it lands before your next event.",
                isOn: $prefs.suggestionsFollowCalendar
            )
        }
    }

    // MARK: - Habits

    private var habitsStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(state.habitStore.habits.sorted { $0.sortOrder < $1.sortOrder }) { habit in
                habitRow(habit)
            }
            HStack {
                ChipButton(label: "Add Habit") { _ = state.habitStore.add(name: "") }
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
        }
        // The flow's own exits don't unmount the page the way closing Settings
        // does, so half-typed rows are tidied when the step goes away.
        .onDisappear { state.habitStore.pruneEmptyNames() }
    }

    private func habitRow(_ habit: Habit) -> some View {
        HStack(spacing: 10) {
            StylePicker(icon: habit.icon, colorName: habit.colorName, onChange: { icon, color in
                var updated = habit
                updated.icon = icon
                updated.colorName = color
                state.habitStore.update(updated)
            }, box: 30, iconSize: 18)
            TextField("Habit name", text: Binding(
                get: { habit.name },
                set: { newName in
                    var updated = habit
                    updated.name = newName
                    state.habitStore.update(updated)
                }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 18))
            .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 8)
            IconButton(symbol: "xmark", size: 14, box: 24) {
                state.habitStore.delete(id: habit.id)
            }
            .accessibilityLabel("Remove \(habit.name)")
        }
    }

    // MARK: - Calendars

    /// Asks for access here, with the reason on screen, rather than in the
    /// batch at the end — the list below it is the reason.
    @ViewBuilder
    private var calendarsStep: some View {
        let calendars = state.calendarService
        VStack(alignment: .leading, spacing: 18) {
            if calendars.hasAccess {
                Text(CalendarRole.explanation)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                CalendarRolesList(state: state)
            } else if calendars.authorizationStatus == .denied {
                Text("Calendar access is off. Turn it on for Lantern in System Settings "
                     + "under Privacy & Security, then set your calendars up in Settings.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Lantern reads your calendar so a session can run until your next "
                     + "meeting, and so appointments you have to leave for aren’t planned over. "
                     + "Nothing leaves this device.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ChipButton(label: "Connect calendar", prominent: true) {
                    Task { @MainActor in await calendars.requestAccess() }
                }
            }
        }
    }

    // MARK: - Reminders

    #if os(macOS)
    @ViewBuilder
    private var remindersStep: some View {
        @Bindable var prefs = state.preferences
        VStack(alignment: .leading, spacing: 22) {
            LaunchAtLoginToggle()
            SettingToggle(
                label: "Remind me when I'm working without a session",
                isOn: Binding(get: { state.idleNudgesEnabled },
                              set: { state.idleNudgesEnabled = $0 })
            )
            SettingStepper(
                label: "After",
                detail: "How long with no session running before the reminder appears.",
                value: $prefs.idleAfterMinutes,
                range: PreferencesStore.Limits.idleAfterMinutes,
                isEnabled: state.idleNudgesEnabled
            )
            SettingTimeRange(
                label: "Working hours",
                detail: "The reminder stays quiet outside this window.",
                startMinute: $prefs.workdayStartMinute,
                endMinute: $prefs.workdayEndMinute,
                isEnabled: state.idleNudgesEnabled
            )
            SettingToggle(label: "Weekdays only", isOn: $prefs.workdayWeekdaysOnly)
                .opacity(state.idleNudgesEnabled ? 1 : 0.5)
                .disabled(!state.idleNudgesEnabled)
        }
    }
    #else
    private var remindersStep: some View { EmptyView() }
    #endif

    // MARK: - Ready

    private var readyStep: some View {
        let features = state.preferences
        return VStack(alignment: .leading, spacing: 14) {
            summaryRow("Using", featureSummary)
            if features.sessionsEnabled {
                summaryRow("Session types",
                           state.sessionTypeStore.orderedTypes.map(\.name).joined(separator: ", "))
            }
            if features.habitsEnabled {
                summaryRow("Habits", habitSummary)
            }
            if features.sessionsEnabled {
                summaryRow("Summaries", promptedTypeSummary)
                summaryRow("Focus / break",
                           "\(state.preferences.focusBlockMinutes)m focus, \(state.preferences.breakBlockMinutes)m break")
                summaryRow("Sit / stand",
                           "\(state.preferences.sitMinutes)m sitting, \(state.preferences.standMinutes)m standing")
            }
            summaryRow("Calendars", calendarSummary)
            #if os(macOS)
            if features.sessionsEnabled {
                summaryRow("Reminder", reminderSummary)
            }
            #endif

            if let note = permissionNote {
                Text(note)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
    }

    /// The parts switched on, by name — or, with all of them off, what's
    /// left: the day itself, and notes on it.
    private var featureSummary: String {
        let names = LanternFeature.available.filter { $0.isOn(state.preferences) }.map(\.name)
        return names.isEmpty ? "Notes only" : names.joined(separator: ", ")
    }

    /// "2 Work, 1 Personal" — the calendars that are read, by role.
    private var calendarSummary: String {
        guard state.calendarService.hasAccess else { return "Not connected" }
        let roles = state.calendarService.availableCalendars().map(state.calendarService.role(for:))
        let counts = [CalendarRole.work, .personal, .shared].compactMap { role -> String? in
            let count = roles.filter { $0 == role }.count
            return count > 0 ? "\(count) \(role.label)" : nil
        }
        return counts.isEmpty ? "None in use" : counts.joined(separator: ", ")
    }

    private var promptedTypeSummary: String {
        let names = state.sessionTypeStore.orderedTypes.filter(\.reflectionEnabled).map(\.name)
        if names.isEmpty { return "No types" }
        if names.count == state.sessionTypeStore.orderedTypes.count { return "Every type" }
        return names.joined(separator: ", ")
    }

    private var habitSummary: String {
        let names = state.habitStore.habits
            .filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.sortOrder < $1.sortOrder }
            .map(\.name)
        return names.isEmpty ? "None yet" : names.joined(separator: ", ")
    }

    /// What Lantern is about to ask for, and why — calendar so a session can
    /// run until the next meeting, and on the phone notifications for the
    /// sit/stand prompt. Nil when there's nothing left to ask.
    private var permissionNote: String? {
        let calendar = "calendar so a session can run until your next meeting"
        #if os(iOS)
        let notifications = "notifications so it can tell you when to sit or stand"
        return state.calendarService.hasAccess
            ? "Lantern will ask for notification access next, so it can tell you when to sit or stand."
            : "Lantern will ask for calendar and notification access next — \(calendar), \(notifications)."
        #else
        return state.calendarService.hasAccess
            ? nil
            : "Lantern will ask for calendar access next, \(calendar)."
        #endif
    }

    #if os(macOS)
    private var reminderSummary: String {
        guard state.idleNudgesEnabled else { return "Off" }
        let window = "\(TimeOfDay.label(minuteOfDay: state.preferences.workdayStartMinute))–"
            + "\(TimeOfDay.label(minuteOfDay: state.preferences.workdayEndMinute))"
        let days = state.preferences.workdayWeekdaysOnly ? "weekdays" : "every day"
        return "After \(state.preferences.idleAfterMinutes)m, \(window), \(days)"
    }
    #endif

    private func summaryRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// The door into setup: the lantern's light, its name, one line, and one
/// button. Nothing to read and nothing to decide — the steps after it do that.
struct OnboardingSplash: View {
    let onStart: () -> Void

    static let tagline = "A little light on every day"

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            VStack(spacing: 20) {
                SplashLight()
                VStack(spacing: 10) {
                    Text("Lantern")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(Self.tagline)
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 32)
            Spacer(minLength: 24)
            Button(action: onStart) {
                Text("Start Setup")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.onFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(Capsule().fill(Theme.accent))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 420)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The break's breathing light, drawn small: the same cells and glow,
/// growing out of the dark at the centre and drawing back into it. The
/// splash has no loop playing to keep time with, so it breathes evenly on
/// its own — and holds still, lit, when motion is turned down.
struct SplashLight: View {
    var size: CGFloat = 240
    /// A fixed point in the breath instead of breathing — for snapshots.
    var heldLevel: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// From the dark, so the first thing it does is light up.
    @State private var start = Date()

    /// What the splash's page is filled with: the same black the light
    /// grows out of, so there's no edge to the grid.
    static let pageColor = Color.black

    /// In and straight back out, evenly — the splash isn't up long enough
    /// for the break's held breath.
    private static let breath = Breath(period: 8, rise: 4, hold: 0)
    /// Fifteen cells across, so the light at its fullest just fits.
    private static let cellsAcross: CGFloat = 15

    var body: some View {
        BreathingGrid(pitch: size / Self.cellsAcross) { date in
            if let heldLevel { return heldLevel }
            if reduceMotion { return 0.7 }
            return Self.breath.level(atPhase: date.timeIntervalSince(start) / Self.breath.period)
        }
        .frame(width: size, height: size)
        // The grid's edge fades into the page rather than ending in a square.
        .mask(RadialGradient(colors: [.black, .black, .clear], center: .center,
                             startRadius: 0, endRadius: size / 2))
        .accessibilityHidden(true)
    }
}
