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

    /// The tabs this platform has. The Day tab is the plan's — the ideal day,
    /// the autopilot, the week — and only the Mac plans; the phone keeps its
    /// calendar under General instead.
    static var available: [SettingsTab] {
        #if os(macOS)
        allCases
        #else
        allCases.filter { $0 != .day }
        #endif
    }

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

    var body: some View {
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

            // One line under the bar, scrolling sideways — edge to edge, so
            // a tab past the screen's edge slides in rather than being cut
            // off — where it's too wide for the screen.
            ScrollView(.horizontal, showsIndicators: false) { tabRow }
                .contentMargins(.horizontal, SettingsLayout.gutter, for: .scrollContent)
                .padding(.top, 6)
                .padding(.bottom, 8)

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
        #if os(macOS)
        idealDaySection.settingsSection()
        sectionDivider
        autopilotSection.settingsSection()
        sectionDivider
        calendarSection.settingsSection()
        sectionDivider
        weekSection.settingsSection()
        #endif
    }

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
        #if os(iOS)
        calendarSection.settingsSection()
        sectionDivider
        #endif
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

    private func sectionHeader(_ title: String, buttonLabel: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
                .font(SettingsFont.sectionTitle)
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
            Spacer(minLength: 8)
            ChipButton(label: buttonLabel, action: action)
        }
        .padding(.bottom, 16)
    }

    // MARK: - Sit / stand

    /// The ratio the posture clock runs to. It belongs to the whole day
    /// rather than to a session, so it sits on its own rather than in the
    /// per-type table above — which only says *whether* a type runs the clock.
    private var postureSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsSectionTitle(
                title: "Sit / Stand",
                detail: "How long each posture lasts before Lantern asks you to switch. "
                    + "Applies to the session types with Sit/Stand switched on above."
            )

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
    }

    /// What the two numbers add up to, said back in the terms people actually
    /// use for this — "50 on, 10 off, standing about 1h40m of an 8-hour day".
    private var postureRatioSummary: String {
        let sit = state.preferences.sitMinutes
        let stand = state.preferences.standMinutes
        let cycle = sit + stand
        guard cycle > 0 else { return "" }
        let standingPerDay = Int((Double(stand) / Double(cycle) * 8 * 60).rounded())
        return "A \(cycle)-minute cycle — about \(TimeFormatting.shortDuration(TimeInterval(standingPerDay) * 60)) standing across an eight-hour day."
    }

    // MARK: - Recommendations

    /// What the "up next" chip on the session bar offers, and how long it
    /// offers it for.
    private var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsSectionTitle(
                title: "Recommendations",
                detail: "Lantern alternates focus and breaks, and steers toward whichever "
                    + "type is furthest from its daily goal."
            )

            SettingToggle(label: "Suggest what to do next", isOn: Binding(
                get: { state.preferences.suggestionsEnabled },
                set: { state.preferences.suggestionsEnabled = $0 }
            ))

            SettingStepper(
                label: "Focus block",
                detail: "The length suggested when no daily goal is setting one.",
                value: Binding(
                    get: { state.preferences.focusBlockMinutes },
                    set: { state.preferences.focusBlockMinutes = $0 }
                ),
                range: PreferencesStore.Limits.blockMinutes,
                isEnabled: state.preferences.suggestionsEnabled
            )

            #if os(iOS)
            // The Mac keeps this with the ideal day it shapes.
            SettingStepper(
                label: "Break",
                detail: "The length suggested after a focus block.",
                value: Binding(
                    get: { state.preferences.breakBlockMinutes },
                    set: { state.preferences.breakBlockMinutes = $0 }
                ),
                range: PreferencesStore.Limits.blockMinutes,
                isEnabled: state.preferences.suggestionsEnabled
            )
            #endif

            SettingToggle(
                label: "Work around my calendar",
                detail: "Shortens a suggestion so it lands before your next event, and "
                    + "offers a Meeting when one is about to start.",
                isOn: Binding(
                    get: { state.preferences.suggestionsFollowCalendar },
                    set: { state.preferences.suggestionsFollowCalendar = $0 }
                )
            )
            .opacity(state.preferences.suggestionsEnabled ? 1 : 0.5)
            .disabled(!state.preferences.suggestionsEnabled)
        }
    }

    // MARK: - Reminders

    #if os(macOS)
    /// Only macOS can tell whether you're at the computer, so the idle
    /// reminder — and everything that shapes it — exists there alone.
    private var remindersSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsSectionTitle(
                title: "Reminders",
                detail: "A nudge when you're at the computer working, but haven't "
                    + "started a session."
            )

            LaunchAtLoginToggle()

            SettingToggle(label: "Remind me when I'm working without a session", isOn: Binding(
                get: { state.idleNudgesEnabled },
                set: { state.idleNudgesEnabled = $0 }
            ))

            SettingStepper(
                label: "After",
                detail: "How long with no session running before the reminder appears.",
                value: Binding(
                    get: { state.preferences.idleAfterMinutes },
                    set: { state.preferences.idleAfterMinutes = $0 }
                ),
                range: PreferencesStore.Limits.idleAfterMinutes,
                isEnabled: state.idleNudgesEnabled
            )

            SettingTimeRange(
                label: "Working hours",
                detail: "The reminder stays quiet outside this window.",
                startMinute: Binding(
                    get: { state.preferences.workdayStartMinute },
                    set: { state.preferences.workdayStartMinute = $0 }
                ),
                endMinute: Binding(
                    get: { state.preferences.workdayEndMinute },
                    set: { state.preferences.workdayEndMinute = $0 }
                ),
                isEnabled: state.idleNudgesEnabled
            )

            SettingToggle(label: "Weekdays only", isOn: Binding(
                get: { state.preferences.workdayWeekdaysOnly },
                set: { state.preferences.workdayWeekdaysOnly = $0 }
            ))
            .opacity(state.idleNudgesEnabled ? 1 : 0.5)
            .disabled(!state.idleNudgesEnabled)
        }
    }
    #endif

    // MARK: - Reset

    private var resetSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Reset")
                .font(SettingsFont.sectionTitle)
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
                .padding(.bottom, 16)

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
        VStack(alignment: .leading, spacing: 14) {
            Text("Sync")
                .font(SettingsFont.sectionTitle)
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
                .padding(.bottom, 16)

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
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Habits", buttonLabel: "Add Habit") {
                addHabit()
            }

            ForEach(state.habitStore.habits.sorted { $0.sortOrder < $1.sortOrder }) { habit in
                habitRow(habit)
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
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Session Types", buttonLabel: "Add Session Type") {
                state.sessionTypeStore.addType()
            }

            Text("Summary asks how the session went when it ends. Turning it off "
                 + "only stops the prompt — you can still write one up from the day's list.")
                .font(SettingsFont.detail)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 2)

            HStack {
                Text("Type")
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                columnHeader("Sit/Stand")
                columnHeader("Websites")
                columnHeader("Summary")
                Color.clear.frame(width: 24, height: 1)
            }

            ForEach(state.sessionTypeStore.orderedTypes) { config in
                sessionTypeRow(config)
            }
        }
    }

    /// One column's label. Scales rather than wraps: "Sit/Stand" is wider than
    /// the column it names on a phone, and three headers on two lines each
    /// would push the table's rows out of line with them.
    private func columnHeader(_ title: String) -> some View {
        Text(title)
            .font(SettingsFont.body)
            .foregroundStyle(Theme.textSecondary)
            .scalableTitle(minScale: 0.7)
            .frame(width: toggleColumnWidth)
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
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Blocked Websites", buttonLabel: "Add Website") {
                isAddingSite = true
            }

            safariExtensionNotice

            if isAddingSite {
                HStack {
                    TextField("example.com", text: $newSiteText)
                        .textFieldStyle(.plain)
                        .font(SettingsFont.label)
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Theme.control)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .onSubmit { commitNewSite() }
                    ChipButton(label: "Add", prominent: true) { commitNewSite() }
                }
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

    /// A Break is five minutes of nothing, and this is what keeps it that way:
    /// the work sites out of reach, and on the Mac the screen covered.
    private var breaksSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Breaks", buttonLabel: "Add Website") {
                isAddingBreakSite = true
            }
            Text(Self.breaksDetail)
                .font(SettingsFont.body)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            #if os(macOS)
            SettingToggle(label: "Cover the screen during a break",
                          detail: "Every display, with a way out if you need one.",
                          isOn: Binding(get: { state.preferences.breakCoversScreen },
                                        set: { state.preferences.breakCoversScreen = $0 }))
            #endif
            #if os(macOS)
            breakMusicSettings
            #endif
            SettingToggle(label: "Block these work sites during a break",
                          isOn: Binding(get: { state.preferences.breakBlocksWorkSites },
                                        set: { state.preferences.breakBlocksWorkSites = $0 }))

            if isAddingBreakSite {
                HStack {
                    TextField("example.com", text: $newBreakSiteText)
                        .textFieldStyle(.plain)
                        .font(SettingsFont.label)
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Theme.control)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .onSubmit { commitNewBreakSite() }
                    ChipButton(label: "Add", prominent: true) { commitNewBreakSite() }
                }
            }

            ForEach(state.websiteBlocker.breakSites, id: \.self) { site in
                HStack {
                    Text(site)
                        .font(SettingsFont.label)
                        .foregroundStyle(state.preferences.breakBlocksWorkSites
                                         ? Theme.textPrimary : Theme.textTertiary)
                    Spacer()
                    deleteButton { state.websiteBlocker.removeBreakSite(site) }
                }
            }
        }
    }

    #if os(macOS)
    /// The playlist row only matters when the playlist is what plays —
    /// though "Start playlist" on the break reaches it either way.
    private var playsPlaylist: Bool { state.preferences.breakSound == .playlist }

    /// A break's sound, how its light breathes, and which playlist — read
    /// from Music when asked, so opening Settings doesn't raise the
    /// permission prompt.
    @ViewBuilder
    private var breakMusicSettings: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("Sound during a break")
                    .font(SettingsFont.label)
                    .foregroundStyle(Theme.textPrimary)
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
            Text("The breathing loop plays with the light on the break’s screen, and stops when the "
                 + "break ends. Music you were already playing is left playing, with the loop a "
                 + "button away. A playlist plays from the Music app, shuffled, and carries on "
                 + "after.")
                .font(SettingsFont.detail)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 10) {
            Text("Breathing light")
                .font(SettingsFont.label)
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 8)
            Menu {
                ForEach(BreathingStyle.allCases, id: \.self) { style in
                    Button(style.label) { state.preferences.breathingStyle = style }
                }
            } label: {
                MenuChipLabel(text: state.preferences.breathingStyle.label)
            }
            .menuChipStyle()
        }
        HStack(spacing: 10) {
            Text("Playlist")
                .font(SettingsFont.label)
                .foregroundStyle(playsPlaylist ? Theme.textPrimary : Theme.textTertiary)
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
        .opacity(playsPlaylist ? 1 : 0.5)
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
                     ? "Safari isn’t blocking: turn on the Lantern extension in Safari."
                     : "Safari can’t see the Lantern extension. Keep Lantern in your Applications folder.")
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
    private static let breaksDetail = "A Break is a few minutes of doing nothing — the plan puts one "
        + "after every focus block. These keep it that way."
    #else
    private static let breaksDetail = "A Break is a few minutes of doing nothing. These keep it that way."
    #endif

    #if os(macOS)
    /// What you've told Cadence events are, from the morning sheet — listed
    /// so a correction is never invisible, and can be taken back.
    @ViewBuilder
    private var taughtEvents: some View {
        let rules = state.calendarService.titleRules.sorted { $0.key < $1.key }
        if !rules.isEmpty {
            Text("Events you’ve taught it")
                .font(SettingsFont.body)
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 6)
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

    // MARK: - Ideal day

    private var idealDaySection: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsSectionTitle(
                title: "Ideal day",
                detail: "What each kind of day looks like when it goes to plan. Each "
                    + "morning's plan is made from it and your calendar."
            )
            IdealDayEditor(state: state)
        }
    }

    // MARK: - Your week

    /// The last seven days, counted — and, where Apple's on-device model is
    /// here, written up from those counts and what you wrote.
    private var weekSection: some View {
        let digest = state.weekDigest()
        return VStack(alignment: .leading, spacing: 12) {
            SettingsSectionTitle(title: "Your week", detail: "The last seven days, counted.")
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
                SettingToggle(label: "Morning note",
                              detail: "A couple of sentences on the morning sheet, written on this device.",
                              isOn: Binding(get: { state.preferences.writesMorningNote },
                                            set: { state.preferences.writesMorningNote = $0 }))
                    .padding(.top, 6)
            }
        }
    }

    // MARK: - Autopilot

    private var autopilotSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsSectionTitle(
                title: "Autopilot",
                detail: "Once you’ve started your day, how much of the plan runs itself."
            )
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
            #if os(macOS)
            Text("When you step away mid-session, the session ends at your last keystroke, "
                 + "and coming back after a while asks what the time was.")
                .font(SettingsFont.detail)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            #else
            Text("Sessions only start themselves on the Mac, which can tell when you’re at it; "
                 + "here the plan shows what’s next.")
                .font(SettingsFont.detail)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            #endif
        }
    }

    #endif

    // MARK: - Calendar

    private var calendarSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Calendar", buttonLabel: "Configure") {
                Task { @MainActor in
                    await state.calendarService.requestAccess()
                }
            }

            if state.calendarService.hasAccess {
                Text(CalendarRole.explanation)
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                CalendarRolesList(state: state)
                #if os(macOS)
                taughtEvents
                #endif
            } else {
                Text("Lantern needs calendar access to plan sessions around your events. Click Configure to grant it.")
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}
