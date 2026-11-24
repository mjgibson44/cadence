import SwiftUI
import UniformTypeIdentifiers

/// Full-window settings overlay: habits, session types (sit/stand + website
/// blocking per type), the sit/stand ratio, what Cadence recommends next, the
/// idle reminder and the hours it keeps, blocked websites, sync, calendar
/// selection, and the way back to the first-run flow.
/// Settings in four groups, so no one page has to hold all of it.
enum SettingsTab: String, CaseIterable, Identifiable {
    case day, sessions, habits, focus, general

    var id: String { rawValue }

    /// The tabs. The Day tab is the plan's — the ideal day, the autopilot,
    /// the week — and on the phone it leads with the switch that lets the
    /// phone run the day at all.
    static var available: [SettingsTab] { allCases }

    var label: String {
        switch self {
        case .day: "Day"
        case .sessions: "Sessions"
        case .habits: "Habits"
        case .focus: "Focus & breaks"
        case .general: "General"
        }
    }
}

struct SettingsSheet: View {
    @Bindable var state: AppState
    /// False where the page sits under a bar that already names it and has
    /// the way back — which is everywhere now; true only for a snapshot of
    /// the page on its own.
    var showsHeader = true
    @State private var tab: SettingsTab = SettingsTab.available[0]
    #if os(iOS)
    @State private var scroll = ScrollPosition(edge: .top)
    #endif

    var body: some View {
        #if os(iOS)
        // On the phone the title and the tabs scroll away with the
        // sections, as every page's head does, leaving the bar its buttons.
        ScrollView {
            PageHeader()
            tabScroller
            SettingsContent(state: state, tab: tab)
        }
        .scrollPosition($scroll)
        // A new tab opens at its top, not wherever the last one was left.
        .onChange(of: tab) { scroll.scrollTo(edge: .top) }
        .background(Theme.background)
        #else
        sheet
        #endif
    }

    private var sheet: some View {
        VStack(spacing: 0) {
            // Header stays put while the sections scroll. Every control saves
            // as you change it, so there's no Save/Cancel to confirm.
            if showsHeader {
                HStack {
                    Text("Settings")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .scalableTitle()
                    Spacer(minLength: 8)
                    IconButton(symbol: "xmark", size: 20, box: 30) {
                        state.closeUtility()
                    }
                    // Cancels the hover box's slack so the X stays on the gutter.
                    .padding(.trailing, -5)
                }
                .settingsColumn()
                .padding(.top, 20)
                .padding(.bottom, 12)
            }

            tabScroller

            // Unpadded, so the rules between sections run the full width of
            // the page; each section keeps to the measure itself.
            ScrollView {
                SettingsContent(state: state, tab: tab)
            }
            // A new tab opens at its top, not wherever the last one was left.
            .id(tab)
        }
        .background(Theme.background)
    }

    /// One line under the bar, scrolling sideways — edge to edge, so a tab
    /// past the screen's edge slides in rather than being cut off — where
    /// it's too wide for the screen.
    private var tabScroller: some View {
        ScrollView(.horizontal, showsIndicators: false) { tabRow }
            .contentMargins(.horizontal, SettingsLayout.gutter, for: .scrollContent)
            .padding(.top, 6)
            .padding(.bottom, 8)
    }

    private var tabRow: some View {
        HStack(spacing: 6) {
            ForEach(SettingsTab.available) { option in
                SettingsTabButton(label: option.label, isSelected: tab == option) {
                    tab = option
                }
            }
        }
    }
}

/// One of the tabs under the bar: a capsule, lit while it's the one showing —
/// the app's buttons, in the shape of a choice.
private struct SettingsTabButton: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(isSelected || isHovered ? Theme.textPrimary : Theme.textSecondary)
                .padding(.horizontal, 14)
                .frame(height: Theme.controlHeight)
                .background(Capsule().fill(isSelected ? Theme.controlHover
                                           : (isHovered ? Theme.control : .clear)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The settings sections — kept ScrollView-free so snapshots can render it.
/// Shows one tab's sections, or every section when no tab is given.
struct SettingsContent: View {
    @Bindable var state: AppState
    var tab: SettingsTab? = nil

    @State private var newSiteText = ""
    @State private var isAddingSite = false
    @State private var newBreakSiteText = ""
    @State private var weekReview: String?
    @State private var musicPlaylists: [String] = []
    @State private var isWritingReview = false
    @State private var isAddingBreakSite = false
    @FocusState private var focusedHabitId: String?
    @State private var pendingDeletion: PendingDeletion?
    @State private var isConfirmingReset = false
    @State private var isConfirmingTypeReset = false
    @State private var didReset = false

    private enum PendingDeletion: Identifiable {
        case habit(Habit)
        case sessionType(SessionTypeConfig)

        var id: String {
            switch self {
            case .habit(let habit): "habit-\(habit.id)"
            case .sessionType(let config): "type-\(config.id)"
            }
        }

        var name: String {
            switch self {
            case .habit(let habit): habit.name
            case .sessionType(let config): config.name
            }
        }
    }

    /// Each of the session-type table's switch columns. Narrower than it was
    /// with two of them: a third column has to come from somewhere, and a
    /// 26pt checkbox in an 84pt column was mostly air.
    private let toggleColumnWidth: CGFloat = 62

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch tab {
            case .day: daySections
            case .sessions: sessionSections
            case .habits: habitsSection.settingsSection()
            case .focus: focusSections
            case .general: generalSections
            case nil:
                #if os(macOS)
                daySections
                sectionDivider
                #endif
                sessionSections
                sectionDivider
                habitsSection.settingsSection()
                sectionDivider
                focusSections
                sectionDivider
                generalSections
            }
        }
        .onAppear { state.websiteBlocker.refreshSafariExtensionState() }
        .onDisappear { state.habitStore.pruneEmptyNames() }
        .alert(
            "Delete “\(pendingDeletion?.name ?? "")”?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            presenting: pendingDeletion
        ) { item in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { confirmDeletion(item) }
        } message: { item in
            switch item {
            case .habit:
                Text("Its completion history will be deleted too.")
            case .sessionType:
                Text("This can’t be undone.")
            }
        }
    }

    private func confirmDeletion(_ item: PendingDeletion) {
        switch item {
        case .habit(let habit):
            state.habitStore.delete(id: habit.id)
        case .sessionType(let config):
            state.sessionTypeStore.delete(id: config.id)
        }
    }

    // MARK: - Tabs

    /// How the day goes: its shape, how much runs itself, the calendar it's
    /// planned around, and how the week went.
    @ViewBuilder private var daySections: some View {
        #if os(iOS)
        // The phone keeps its calendar under General, where it's also what
        // "until the next event" reads.
        phoneDaySection.settingsSection()
        if state.preferences.runsDayHere {
            sectionDivider
            idealDaySection.settingsSection()
            sectionDivider
            autopilotSection.settingsSection()
            sectionDivider
            weekSection.settingsSection()
        }
        #else
        MacNavStylePicker().settingsSection()
        sectionDivider
        idealDaySection.settingsSection()
        sectionDivider
        autopilotSection.settingsSection()
        sectionDivider
        calendarSection.settingsSection()
        sectionDivider
        weekSection.settingsSection()
        #endif
    }

    #if os(iOS)
    /// Whether this phone runs the day, and how it says so while it's put
    /// away.
    private var phoneDaySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(
                title: "On this \(DeviceKind.current.name)",
                detail: "Plan the day, prompt through it and keep sit/stand here — for days away "
                    + "from your Mac, or without one. One device runs the day at a time: Take over "
                    + "moves it, session and all."
            )
            SettingsGroup {
                SettingToggle(
                    label: "Run my day on this \(DeviceKind.current.name)",
                    detail: "Prompts arrive as Time Sensitive notifications while Lantern is closed.",
                    isOn: Binding(get: { state.preferences.runsDayHere },
                                  set: { state.preferences.runsDayHere = $0 }))
                SettingToggle(
                    label: "Session on the Lock Screen",
                    detail: "A Live Activity — on the Lock Screen, in the Dynamic Island, and full "
                        + "screen in StandBy while the iPhone charges on its side.",
                    isOn: Binding(get: { state.preferences.liveActivityEnabled },
                                  set: {
                                      state.preferences.liveActivityEnabled = $0
                                      state.updateReminders(force: true)
                                  }))
            }
        }
    }
    #endif

    /// What a session can be, and how it runs.
    @ViewBuilder private var sessionSections: some View {
        sessionTypesSection.settingsSection()
        sectionDivider
        postureSection.settingsSection()
        sectionDivider
        recommendationsSection.settingsSection()
    }

    /// Keeping work work and breaks breaks.
    @ViewBuilder private var focusSections: some View {
        #if os(macOS)
        remindersSection.settingsSection()
        sectionDivider
        #endif
        websitesSection.settingsSection()
        sectionDivider
        breaksSection.settingsSection()
    }

    @ViewBuilder private var generalSections: some View {
        featuresSection.settingsSection()
        sectionDivider
        #if os(iOS)
        calendarSection.settingsSection()
        sectionDivider
        #else
        startupSection.settingsSection()
        sectionDivider
        #endif
        if HistoryWindow.sellsUnlock {
            UnlockSettingsSection(state: state).settingsSection()
            sectionDivider
        }
        syncSection.settingsSection()
        sectionDivider
        resetSection.settingsSection()
    }

    /// Edge to edge: the sections keep to the measure, the rules between
    /// them don't.
    private var sectionDivider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 1)
            .frame(maxWidth: .infinity)
    }

    private func sectionHeader(_ title: String, help: String? = nil, buttonLabel: String,
                               action: @escaping () -> Void) -> some View {
        HStack {
            SettingsTitleText(title: title, help: help)
            Spacer(minLength: 8)
            ChipButton(label: buttonLabel, action: action)
        }
        .padding(.bottom, SettingsLayout.titleSpacing)
    }

    // MARK: - Features

    /// The switches the first step of setup offered, where they can be found
    /// again.
    private var featuresSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(
                title: "Features",
                detail: "Switch off what you don’t use and it’s hidden everywhere. "
                    + "Anything you’ve logged is kept, and comes back with it."
            )
            FeatureToggles(preferences: state.preferences)
        }
    }

    // MARK: - Sit / stand

    /// The ratio the posture clock runs to. It belongs to the whole day
    /// rather than to a session, so it sits on its own rather than in the
    /// per-type table above — which only says *whether* a type runs the clock.
    private var postureSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(
                title: "Sit / Stand",
                help: "How long each posture lasts before Lantern asks you to switch, "
                    + "for the session types with Sit/Stand on."
            )

            // The lengths only mean something while a type runs the clock.
            if usesPostureClock {
                SettingsGroup {
                    SettingStepper(label: "Sit for", value: Binding(
                        get: { state.preferences.sitMinutes },
                        set: { state.preferences.sitMinutes = $0 }
                    ), range: PreferencesStore.Limits.phaseMinutes)

                    SettingStepper(label: "Stand for", value: Binding(
                        get: { state.preferences.standMinutes },
                        set: { state.preferences.standMinutes = $0 }
                    ), range: PreferencesStore.Limits.phaseMinutes)

                    Text(postureRatioSummary)
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
                .transition(.opacity)
            } else {
                Text("Turn on Sit/Stand for a session type above.")
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: usesPostureClock)
    }

    private var usesPostureClock: Bool {
        state.sessionTypeStore.orderedTypes.contains { $0.sitStandEnabled }
    }

    /// What the two numbers add up to, in the terms people use for this —
    /// "60-min cycle · about 1h 20m standing per 8h day".
    private var postureRatioSummary: String {
        let sit = state.preferences.sitMinutes
        let stand = state.preferences.standMinutes
        let cycle = sit + stand
        guard cycle > 0 else { return "" }
        let standingPerDay = Int((Double(stand) / Double(cycle) * 8 * 60).rounded())
        return "\(cycle)-min cycle · about \(TimeFormatting.shortDuration(TimeInterval(standingPerDay) * 60)) standing per 8h day"
    }

    // MARK: - Recommendations

    /// What the "up next" chip on the session bar offers, and how long it
    /// offers it for.
    private var recommendationsSection: some View {
        let isOn = state.preferences.suggestionsEnabled
        return VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(title: "Recommendations")

            SettingsGroup {
                SettingToggle(
                    label: "Suggest what to do next",
                    help: "Lantern alternates focus and breaks, and takes turns between "
                        + "the kinds of break.",
                    isOn: Binding(
                        get: { state.preferences.suggestionsEnabled },
                        set: { state.preferences.suggestionsEnabled = $0 }
                    )
                )

                if isOn {
                    #if os(iOS)
                    // The Mac keeps both lengths with the ideal day they shape.
                    SettingStepper(
                        label: "Default focus length",
                        help: "The length a suggested focus block runs.",
                        value: Binding(
                            get: { state.preferences.focusBlockMinutes },
                            set: { state.preferences.focusBlockMinutes = $0 }
                        ),
                        range: PreferencesStore.Limits.blockMinutes
                    )
                    .transition(.opacity)

                    SettingStepper(
                        label: "Default break length",
                        help: "The length suggested after a focus block.",
                        value: Binding(
                            get: { state.preferences.breakBlockMinutes },
                            set: { state.preferences.breakBlockMinutes = $0 }
                        ),
                        range: PreferencesStore.Limits.blockMinutes
                    )
                    .transition(.opacity)
                    #endif

                    SettingToggle(
                        label: "Work around my calendar",
                        help: "Ends a suggestion before your next event, and offers a "
                            + "Meeting when one is about to start.",
                        isOn: Binding(
                            get: { state.preferences.suggestionsFollowCalendar },
                            set: { state.preferences.suggestionsFollowCalendar = $0 }
                        )
                    )
                    .transition(.opacity)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isOn)
    }

    // MARK: - Reminders

    #if os(macOS)
    /// Only macOS can tell whether you're at the computer, so the idle
    /// reminder — and everything that shapes it — exists there alone.
    private var remindersSection: some View {
        let isOn = state.idleNudgesEnabled
        return VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(title: "Reminders")

            VStack(alignment: .leading, spacing: SettingsLayout.groupSpacing) {
                SettingToggle(label: "Remind me when I'm working without a session", isOn: Binding(
                    get: { state.idleNudgesEnabled },
                    set: { state.idleNudgesEnabled = $0 }
                ))

                if isOn {
                    SettingsGroup {
                        SettingStepper(
                            label: "Remind after",
                            value: Binding(
                                get: { state.preferences.idleAfterMinutes },
                                set: { state.preferences.idleAfterMinutes = $0 }
                            ),
                            range: PreferencesStore.Limits.idleAfterMinutes
                        )

                        SettingTimeRange(
                            label: "Working hours",
                            help: "The reminder stays quiet outside these hours.",
                            startMinute: Binding(
                                get: { state.preferences.workdayStartMinute },
                                set: { state.preferences.workdayStartMinute = $0 }
                            ),
                            endMinute: Binding(
                                get: { state.preferences.workdayEndMinute },
                                set: { state.preferences.workdayEndMinute = $0 }
                            )
                        )

                        SettingToggle(label: "Weekdays only", isOn: Binding(
                            get: { state.preferences.workdayWeekdaysOnly },
                            set: { state.preferences.workdayWeekdaysOnly = $0 }
                        ))
                    }
                    .transition(.opacity)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isOn)
    }

    /// Lantern can only notice anything about the day while it's running.
    private var startupSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(title: "Startup")
            LaunchAtLoginToggle()
        }
    }
    #endif

    // MARK: - Reset

    private var resetSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(title: "Reset")

            SettingsGroup {
                HStack {
                    Text("Run the setup walkthrough again")
                        .font(SettingsFont.label)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    ChipButton(label: "Set Up…") {
                        // Closing Settings first: the flow covers the whole
                        // window, and coming out of it onto a stale page
                        // underneath reads as the app having gone backwards.
                        state.closeUtility()
                        state.preferences.hasCompletedOnboarding = false
                    }
                }

                HStack {
                    Text("Erase all sessions, habits and sleep")
                        .font(SettingsFont.label)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    ChipButton(label: "Reset…") { isConfirmingReset = true }
                }
            }
        }
        .alert("Erase all Lantern data?", isPresented: $isConfirmingReset) {
            Button("Cancel", role: .cancel) {}
            Button("Erase Everything", role: .destructive) {
                state.resetAllData()
                didReset = true
            }
        } message: {
            Text("Sessions, habits, sleep, session types and settings will be deleted on this device and in iCloud — including your other devices. This can't be undone.")
        }
        .alert("Data erased", isPresented: $didReset) {
            Button("OK") { state.closeUtility() }
        } message: {
            Text("Quit and reopen Lantern to start fresh.")
        }
    }

    // MARK: - Sync

    private var syncSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(title: "Sync")

            SettingsGroup {
                HStack {
                    Text(state.syncService.backendName)
                        .font(SettingsFont.label)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    Text(syncStatus)
                        .font(SettingsFont.body)
                        .foregroundStyle(Theme.textSecondary)
                        .scalableTitle()
                }
                if let status = state.syncService.lastStatus {
                    Text(status)
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let error = state.syncService.lastError {
                    Text(error)
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.typeRed)
                }
                if state.syncService.isNearCapacity {
                    Text("Synced history is approaching iCloud's size limit.")
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.typeRed)
                }
            }
        }
    }

    private var syncStatus: String {
        guard state.syncService.isCloudEnabled else { return "Signed out — local only" }
        guard let last = state.syncService.lastSyncedAt else { return "Not synced yet" }
        return "Synced \(last.formatted(.dateTime.hour().minute()))"
    }

    private func deleteButton(_ action: @escaping () -> Void) -> some View {
        IconButton(symbol: "xmark", size: 14, box: 24, action: action)
    }

    // MARK: - Habits

    private var habitsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("Habits", buttonLabel: "Add Habit") {
                addHabit()
            }

            SettingsGroup {
                ForEach(state.habitStore.habits.sorted { $0.sortOrder < $1.sortOrder }) { habit in
                    habitRow(habit)
                }
            }
        }
    }

    private func habitRow(_ habit: Habit) -> some View {
        HStack {
            StylePicker(icon: habit.icon, colorName: habit.colorName) { icon, colorName in
                var updated = habit
                updated.icon = icon
                updated.colorName = colorName
                state.habitStore.update(updated)
            }
            TextField("Habit name", text: Binding(
                get: { habit.name },
                set: { newName in
                    var updated = habit
                    updated.name = newName
                    state.habitStore.update(updated)
                }
            ))
            .textFieldStyle(.plain)
            .font(SettingsFont.label)
            .foregroundStyle(Theme.textPrimary)
            .focused($focusedHabitId, equals: habit.id)
            .onSubmit { submitHabit(habit) }
            Spacer()
            CheckBox(isOn: Binding(
                get: { habit.enabled },
                set: { enabled in
                    var updated = habit
                    updated.enabled = enabled
                    state.habitStore.update(updated)
                }
            ), tint: habit.color)
            deleteButton {
                // A blank row abandoned mid-entry has nothing worth confirming.
                if habit.name.trimmingCharacters(in: .whitespaces).isEmpty {
                    state.habitStore.delete(id: habit.id)
                } else {
                    pendingDeletion = .habit(habit)
                }
            }
        }
    }

    private func addHabit(after targetId: String? = nil) {
        let id = state.habitStore.add(name: "", after: targetId)
        // The new row's field doesn't exist until the next render pass.
        DispatchQueue.main.async { focusedHabitId = id }
    }

    /// Enter confirms the habit being typed and starts the next one directly
    /// below it; Enter on an empty row just ends the chain.
    private func submitHabit(_ habit: Habit) {
        if habit.name.trimmingCharacters(in: .whitespaces).isEmpty {
            state.habitStore.delete(id: habit.id)
            focusedHabitId = nil
        } else {
            addHabit(after: habit.id)
        }
    }

    // MARK: - Session types

    private var sessionTypesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("Session Types", buttonLabel: "Add Session Type") {
                state.sessionTypeStore.addType()
            }

            SettingsGroup {
                HStack {
                    Text("Type")
                        .font(SettingsFont.body)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    columnHeader("Sit/Stand", help: "Prompts you to switch between sitting and standing.")
                    columnHeader("Websites", help: "Blocks the sites under Focus & breaks.")
                    columnHeader("Summary", help: "Asks how the session went when it ends. Off only "
                                 + "stops the prompt — you can still write one up from the day’s list.")
                    Color.clear.frame(width: 24, height: 1)
                }

                ForEach(state.sessionTypeStore.orderedTypes) { config in
                    sessionTypeRow(config)
                }

                HStack {
                    ChipButton(label: "Reset to Defaults") { isConfirmingTypeReset = true }
                    Spacer(minLength: 0)
                }
            }
        }
        .resetSessionTypesAlert(isPresented: $isConfirmingTypeReset, store: state.sessionTypeStore)
    }

    /// One column's label. Scales rather than wraps: "Sit/Stand" is wider than
    /// the column it names on a phone, and three headers on two lines each
    /// would push the table's rows out of line with them.
    /// Its explanation is a tooltip on the Mac and lives behind the ⓘ on a
    /// phone, where the column has no room for both.
    private func columnHeader(_ title: String, help: String) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(SettingsFont.body)
                .foregroundStyle(Theme.textSecondary)
                .scalableTitle(minScale: 0.7)
            #if os(iOS)
            InfoTip(text: help, size: 10)
            #endif
        }
        .frame(width: toggleColumnWidth)
        .hoverHelp(help)
    }

    private func sessionTypeRow(_ config: SessionTypeConfig) -> some View {
        HStack {
            StylePicker(icon: config.icon, colorName: config.colorName) { icon, colorName in
                var updated = config
                updated.icon = icon
                updated.colorName = colorName
                state.sessionTypeStore.update(updated)
            }
            TextField("Name", text: Binding(
                get: { config.name },
                set: { newName in
                    var updated = config
                    updated.name = newName
                    state.sessionTypeStore.update(updated)
                }
            ))
            .textFieldStyle(.plain)
            .font(SettingsFont.label)
            .foregroundStyle(Theme.textPrimary)
            Spacer()
            CheckBox(isOn: Binding(
                get: { config.sitStandEnabled },
                set: { enabled in
                    var updated = config
                    updated.sitStandEnabled = enabled
                    state.sessionTypeStore.update(updated)
                }
            ))
            .frame(width: toggleColumnWidth)
            CheckBox(isOn: Binding(
                get: { state.websiteBlocker.shouldBlock(typeId: config.id) },
                set: { state.websiteBlocker.setBlocking($0, for: config.id) }
            ))
            .frame(width: toggleColumnWidth)
            CheckBox(isOn: Binding(
                get: { config.reflectionEnabled },
                set: { enabled in
                    var updated = config
                    updated.reflectionEnabled = enabled
                    state.sessionTypeStore.update(updated)
                }
            ))
            .frame(width: toggleColumnWidth)
            deleteButton { pendingDeletion = .sessionType(config) }
        }
    }

    // MARK: - Blocked websites

    private var websitesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("Blocked Websites",
                          help: "Blocked during the session types with Websites on.",
                          buttonLabel: "Add Website") {
                isAddingSite = true
            }

            SettingsGroup {
                safariExtensionNotice

                if isAddingSite {
                    siteField(text: $newSiteText, onCommit: commitNewSite)
                }

                ForEach(state.websiteBlocker.blockedSites, id: \.self) { site in
                    HStack {
                        Text(site)
                            .font(SettingsFont.label)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        CheckBox(isOn: Binding(
                            get: { state.websiteBlocker.isSiteEnabled(site) },
                            set: { state.websiteBlocker.setSiteEnabled($0, site: site) }
                        ))
                        deleteButton { state.websiteBlocker.removeSite(site) }
                    }
                }
            }
        }
    }

    /// Where a new site is typed, with its Add.
    private func siteField(text: Binding<String>, onCommit: @escaping () -> Void) -> some View {
        HStack {
            TextField("example.com", text: text)
                .textFieldStyle(.plain)
                .font(SettingsFont.label)
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Theme.control)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .onSubmit(onCommit)
            ChipButton(label: "Add", prominent: true, action: onCommit)
        }
    }

    /// A Break is five minutes of nothing, and this is what keeps it that way:
    /// the work sites out of reach, and on the Mac the screen covered.
    private var breaksSection: some View {
        let blocksSites = state.preferences.breakBlocksWorkSites
        return VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(title: "Breaks", help: Self.breaksHelp)

            VStack(alignment: .leading, spacing: SettingsLayout.groupSpacing) {
                #if os(macOS)
                SettingsGroup {
                    SettingToggle(label: "Cover the screen during a break",
                                  help: "Every display, with a way out if you need one.",
                                  isOn: Binding(get: { state.preferences.breakCoversScreen },
                                                set: { state.preferences.breakCoversScreen = $0 }))
                    breakMusicSettings
                }
                #endif

                SettingsGroup {
                    SettingToggle(label: "Block work sites during a break",
                                  isHeading: true,
                                  isOn: Binding(get: { state.preferences.breakBlocksWorkSites },
                                                set: { state.preferences.breakBlocksWorkSites = $0 }))

                    if blocksSites {
                        Group {
                            ForEach(state.websiteBlocker.breakSites, id: \.self) { site in
                                HStack {
                                    Text(site)
                                        .font(SettingsFont.label)
                                        .foregroundStyle(Theme.textPrimary)
                                    Spacer()
                                    deleteButton { state.websiteBlocker.removeBreakSite(site) }
                                }
                            }
                            if isAddingBreakSite {
                                siteField(text: $newBreakSiteText, onCommit: commitNewBreakSite)
                            } else {
                                ChipButton(label: "Add Website") { isAddingBreakSite = true }
                            }
                        }
                        .transition(.opacity)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: blocksSites)
        .animation(.easeInOut(duration: 0.2), value: state.preferences.breakSound)
    }

    #if os(macOS)
    /// The playlist row only matters when the playlist is what plays —
    /// though "Start playlist" on the break reaches it either way.
    private var playsPlaylist: Bool { state.preferences.breakSound == .playlist }

    /// A break's sound, and which playlist when that's the sound — read from
    /// Music when asked, so opening Settings doesn't raise the permission
    /// prompt.
    @ViewBuilder
    private var breakMusicSettings: some View {
        HStack(spacing: 10) {
            SettingLabel(text: "Sound during a break",
                         help: "The breathing loop plays with the light and stops when the break "
                             + "ends; music already playing is left alone. A playlist plays from "
                             + "Music, shuffled, and carries on after.")
            Spacer(minLength: 8)
            Menu {
                ForEach(BreakSound.allCases, id: \.self) { sound in
                    Button(sound.label) { state.preferences.breakSound = sound }
                }
            } label: {
                MenuChipLabel(text: state.preferences.breakSound.label)
            }
            .menuChipStyle()
        }
        if playsPlaylist {
            HStack(spacing: 10) {
                Text("Playlist")
                    .font(SettingsFont.label)
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                Menu {
                    Button("Whatever’s queued in Music") { state.preferences.breakPlaylist = "" }
                    if musicPlaylists.isEmpty {
                        Button("Load playlists from Music") { musicPlaylists = state.breakMusic.playlists() }
                    } else {
                        Divider()
                        ForEach(musicPlaylists, id: \.self) { name in
                            Button(name) { state.preferences.breakPlaylist = name }
                        }
                    }
                } label: {
                    MenuChipLabel(text: state.preferences.breakPlaylist.isEmpty
                                  ? "Whatever’s queued" : state.preferences.breakPlaylist)
                }
                .menuChipStyle()
            }
            .transition(.opacity)
            // When Music won't list them, the name can still be typed: playing a
            // playlist by name needs only playback access.
            if musicPlaylists.isEmpty && state.breakMusic.problem != nil {
                TextField("Playlist name", text: Binding(
                    get: { state.preferences.breakPlaylist },
                    set: { state.preferences.breakPlaylist = $0 }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Theme.control)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            if let problem = state.breakMusic.problem {
                Text(problem)
                    .font(SettingsFont.detail)
                    .foregroundStyle(Theme.statusWarn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    #endif

    private func commitNewBreakSite() {
        state.websiteBlocker.addBreakSite(newBreakSiteText)
        newBreakSiteText = ""
        isAddingBreakSite = false
    }

    /// Safari does its own blocking, through an extension only the user can
    /// switch on. Switched off, it blocks nothing while this list carries on
    /// looking authoritative — so say so here rather than letting the list
    /// imply a coverage it doesn't have.
    @ViewBuilder
    private var safariExtensionNotice: some View {
        switch state.websiteBlocker.safariExtension {
        case .disabled, .notFound:
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(SettingsFont.detail)
                    .foregroundStyle(Theme.statusWarn)
                Text(state.websiteBlocker.safariExtension == .disabled
                     ? "Safari isn’t blocking. Turn on the Lantern extension."
                     : "Safari can’t see Lantern. Keep it in Applications.")
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if state.websiteBlocker.safariExtension == .disabled {
                    ChipButton(label: "Open Safari", prominent: true) {
                        state.websiteBlocker.openSafariExtensionSettings()
                    }
                }
            }
        case .enabled, .unknown:
            EmptyView()
        }
    }

    private func commitNewSite() {
        state.websiteBlocker.addSite(newSiteText)
        newSiteText = ""
        isAddingSite = false
    }

    #if os(macOS)
    private static let breaksHelp = "A few minutes of doing nothing — the plan puts one after "
        + "every focus block."
    #else
    private static let breaksHelp = "A few minutes of doing nothing between focus blocks."
    #endif

    /// What you've told Cadence events are, from the morning sheet — listed
    /// so a correction is never invisible, and can be taken back.
    @ViewBuilder
    private var taughtEvents: some View {
        let rules = state.calendarService.titleRules.sorted { $0.key < $1.key }
        if !rules.isEmpty {
            SettingsGroup {
                Text("Events you’ve taught it")
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
                ForEach(rules, id: \.key) { key, kind in
                    HStack {
                        Text(key.capitalized)
                            .font(SettingsFont.label)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text(kind.label)
                            .font(SettingsFont.body)
                            .foregroundStyle(Theme.textSecondary)
                        IconButton(symbol: "xmark", size: 14, box: 24) {
                            state.calendarService.forgetRule(key)
                        }
                        .accessibilityLabel("Forget \(key)")
                    }
                }
            }
        }
    }

    // MARK: - Ideal day

    private var idealDaySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(
                title: "Ideal day",
                help: "Each kind of day when it goes to plan. Every morning's plan is made "
                    + "from it and your calendar, with focus filling the rest."
            )
            IdealDayEditor(state: state)
        }
    }

    // MARK: - Your week

    /// The last seven days, counted — and, where Apple's on-device model is
    /// here, written up from those counts and what you wrote.
    private var weekSection: some View {
        let digest = state.weekDigest()
        return VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(title: "Your week")
            SettingsGroup {
                if digest.facts.isEmpty {
                    Text("Nothing to count yet.")
                        .font(SettingsFont.body)
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(digest.facts, id: \.self) { fact in
                    Text(fact)
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if OnDeviceLanguage.isAvailable {
                    if let weekReview {
                        Text(weekReview)
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    }
                    if !digest.facts.isEmpty {
                        ChipButton(label: isWritingReview ? "Writing…" : "Write it up") {
                            isWritingReview = true
                            Task { @MainActor in
                                weekReview = try? await OnDeviceLanguage.weekReview(digest: digest.prompt)
                                isWritingReview = false
                            }
                        }
                        .disabled(isWritingReview)
                    }
                }
            }
        }
    }

    // MARK: - Autopilot

    #if os(macOS)
    private static let autopilotHelp = "How much of the plan runs itself once you’ve started your day. "
        + "Nothing switches until you do. Step away mid-session and it ends at your last "
        + "keystroke; come back after a while and Lantern asks what the time was."
    #else
    private static let autopilotHelp = "How much of the plan runs itself once you’ve started your day. "
        + "Nothing switches until you do — answer from the notification, or open Lantern."
    #endif

    private var autopilotSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(
                title: "Autopilot",
                help: Self.autopilotHelp
            )
            SettingsGroup {
                FlowLayout(spacing: 10) {
                    ForEach(Autopilot.Level.allCases) { level in
                        let selected = state.preferences.autopilotLevel == level
                        Button {
                            state.preferences.autopilotLevel = level
                        } label: {
                            Text(level.label)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(selected ? Theme.onFill : Theme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(selected ? Theme.accent : Theme.control))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(state.preferences.autopilotLevel.detail)
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                SettingToggle(
                    label: "Start my day on this \(DeviceKind.current.name)",
                    detail: "Opens the Day Planner the first time you use Lantern on a working morning. "
                        + "Off, you can still start the day here from the Day Planner, and a session "
                        + "started here moves the day over.",
                    isOn: Binding(get: { state.preferences.startsDayHere },
                                  set: { state.preferences.startsDayHere = $0 }))
            }
        }
    }

    // MARK: - Calendar

    private var calendarSection: some View {
        let hasAccess = state.calendarService.hasAccess
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("Calendar",
                          help: hasAccess ? CalendarRole.explanation : nil,
                          buttonLabel: "Configure") {
                Task { @MainActor in
                    await state.calendarService.requestAccess()
                }
            }

            if hasAccess {
                VStack(alignment: .leading, spacing: SettingsLayout.groupSpacing) {
                    CalendarRolesList(state: state)
                    taughtEvents
                }
            } else {
                Text("Allow calendar access to plan around your events.")
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

extension View {
    /// "Reset to Defaults" for the session types, asked first — it takes away
    /// any type you added. Shared by Settings and the first run.
    func resetSessionTypesAlert(isPresented: Binding<Bool>, store: SessionTypeStore) -> some View {
        alert("Reset session types?", isPresented: isPresented) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) { store.resetToDefaults() }
        } message: {
            Text("They go back to "
                 + SessionTypeConfig.defaultTypes.map(\.name).formatted(.list(type: .and))
                 + ", as they first were. Types you added are removed.")
        }
    }
}
