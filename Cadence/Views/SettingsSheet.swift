import SwiftUI
import UniformTypeIdentifiers

/// Full-window settings overlay: habits, session types (sit/stand + website
/// blocking per type), blocked websites, and calendar selection.
struct SettingsSheet: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            // Header stays put while the sections scroll. Every control saves
            // as you change it, so there's no Save/Cancel to confirm.
            HStack {
                Text("Settings")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .scalableTitle()
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", size: 20, box: 30) {
                    state.activePanel = nil
                }
                // Cancels the hover box's slack so the X stays on the gutter.
                .padding(.trailing, -5)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 20)

            Rectangle().fill(Theme.divider).frame(height: 1)

            ScrollView {
                SettingsContent(state: state)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
            }
        }
        .background(Theme.background)
    }
}

/// The settings sections — kept ScrollView-free so snapshots can render it.
struct SettingsContent: View {
    @Bindable var state: AppState

    @State private var newSiteText = ""
    @State private var isAddingSite = false
    @FocusState private var focusedHabitId: String?
    @State private var draggedHabitId: String?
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

    private let toggleColumnWidth: CGFloat = 84

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            habitsSection
            sectionDivider
            sessionTypesSection
            sectionDivider
            displaySection
            sectionDivider
            #if os(macOS)
            remindersSection
            sectionDivider
            #endif
            websitesSection
            sectionDivider
            syncSection
            sectionDivider
            calendarSection
            sectionDivider
            resetSection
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

    private var sectionDivider: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 1)
            .padding(.vertical, 28)
    }

    private func sectionHeader(_ title: String, buttonLabel: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
            Spacer(minLength: 8)
            ChipButton(label: buttonLabel, action: action)
        }
        .padding(.bottom, 16)
    }

    // MARK: - UI display options

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("UI Display")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
                .padding(.bottom, 16)

            settingRow("Day page shows") {
                SegmentedPicker(
                    options: DayDisplayMode.allCases,
                    label: { $0.label },
                    selection: Binding(
                        get: { state.dayDisplayMode },
                        set: { state.dayDisplayMode = $0 }
                    )
                )
            }
            settingRow("Summary shows sessions as") {
                SegmentedToggle(first: "Avg", second: "Time", isSecondSelected: Binding(
                    get: { state.weekTimelineMode },
                    set: { state.weekTimelineMode = $0 }
                ))
            }
            optionRow("Show sleep column in Summary", isOn: Binding(
                get: { state.weekShowSleep },
                set: { state.weekShowSleep = $0 }
            ))
            optionRow("Show habits column in Summary", isOn: Binding(
                get: { state.weekShowHabits },
                set: { state.weekShowHabits = $0 }
            ))
            optionRow("List sessions in Summary", isOn: Binding(
                get: { state.summaryShowSessions },
                set: { state.summaryShowSessions = $0 }
            ))
        }
    }

    /// A label on the left and a control on the right. The label shrinks
    /// rather than shoving a three-segment picker off a narrow window.
    private func settingRow<Control: View>(
        _ label: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 18))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 8)
            control()
        }
    }

    private func optionRow(_ label: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 18))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            CheckBox(isOn: isOn)
        }
    }

    // MARK: - Reminders

    #if os(macOS)
    /// Only macOS can tell whether you're at the computer, so the idle
    /// reminder — and this switch — exist there alone.
    private var remindersSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Reminders")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
                .padding(.bottom, 16)

            optionRow("Remind me when I'm working without a session", isOn: Binding(
                get: { state.idleNudgesEnabled },
                set: { state.idleNudgesEnabled = $0 }
            ))
        }
    }
    #endif

    // MARK: - Reset

    private var resetSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Reset")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
                .padding(.bottom, 16)

            HStack {
                Text("Erase all sessions, habits and sleep")
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                ChipButton(label: "Reset…") { isConfirmingReset = true }
            }
        }
        .alert("Erase all Cadence data?", isPresented: $isConfirmingReset) {
            Button("Cancel", role: .cancel) {}
            Button("Erase Everything", role: .destructive) {
                state.resetAllData()
                didReset = true
            }
        } message: {
            Text("Sessions, habits, sleep, session types and settings will be deleted on this device and in iCloud — including your other devices. This can't be undone.")
        }
        .alert("Data erased", isPresented: $didReset) {
            Button("OK") { state.activePanel = nil }
        } message: {
            Text("Quit and reopen Cadence to start fresh.")
        }
    }

    // MARK: - Sync

    private var syncSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sync")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
                .padding(.bottom, 16)

            HStack {
                Text(state.syncService.backendName)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                Text(syncStatus)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                    .scalableTitle()
            }
            if let status = state.syncService.lastStatus {
                Text(status)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
            }
            if let error = state.syncService.lastError {
                Text(error)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.typeRed)
            }
            if state.syncService.isNearCapacity {
                Text("Synced history is approaching iCloud's size limit.")
                    .font(.system(size: 14))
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
        // Drops that land between rows still end the drag cleanly.
        .onDrop(of: [.text], isTargeted: nil) { _ in
            draggedHabitId = nil
            return true
        }
    }

    private func habitRow(_ habit: Habit) -> some View {
        HStack {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 16, height: 26)
                .contentShape(Rectangle())
                .onDrag {
                    draggedHabitId = habit.id
                    return NSItemProvider(object: habit.id as NSString)
                }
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
            .font(.system(size: 18))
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
        .opacity(draggedHabitId == habit.id ? 0.4 : 1)
        .onDrop(of: [.text], delegate: HabitDropDelegate(
            targetId: habit.id, draggedId: $draggedHabitId, store: state.habitStore
        ))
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

            HStack {
                Text("Type")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("Sit/Stand")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: toggleColumnWidth)
                Text("Websites")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: toggleColumnWidth)
                Color.clear.frame(width: 24, height: 1)
            }

            ForEach(state.sessionTypeStore.orderedTypes) { config in
                sessionTypeRow(config)
            }
        }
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
            .font(.system(size: 18))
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
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Theme.chip)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                        .onSubmit { commitNewSite() }
                    ChipButton(label: "Add", prominent: true) { commitNewSite() }
                }
            }

            ForEach(state.websiteBlocker.blockedSites, id: \.self) { site in
                HStack {
                    Text(site)
                        .font(.system(size: 18))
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
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.statusWarn)
                Text(state.websiteBlocker.safariExtension == .disabled
                     ? "Safari isn’t blocking: turn on the Cadence extension in Safari."
                     : "Safari can’t see the Cadence extension. Keep Cadence in your Applications folder.")
                    .font(.system(size: 15))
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

    // MARK: - Calendar

    private var calendarSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("Calendar", buttonLabel: "Configure") {
                Task { @MainActor in
                    await state.calendarService.requestAccess()
                }
            }

            if state.calendarService.hasAccess {
                ForEach(state.calendarService.availableCalendars(), id: \.calendarIdentifier) { calendar in
                    HStack {
                        Text(calendar.title)
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        CheckBox(isOn: Binding(
                            get: { state.calendarService.isCalendarEnabled(calendar) },
                            set: { _ in state.calendarService.toggleCalendar(calendar) }
                        ))
                    }
                }
            } else {
                Text("Cadence needs calendar access to plan sessions around your events. Click Configure to grant it.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

/// Reorders the habit list live as the dragged row passes over its neighbors.
private struct HabitDropDelegate: DropDelegate {
    let targetId: String
    @Binding var draggedId: String?
    let store: HabitStore

    func dropEntered(info: DropInfo) {
        guard let draggedId, draggedId != targetId else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            store.move(id: draggedId, to: targetId)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedId = nil
        return true
    }
}

/// An icon chip colored to match its item; clicking opens the shared
/// icon + color picker (used by both habit and session type rows).
struct StylePicker: View {
    let icon: String
    let colorName: NamedColor
    let onChange: (String, NamedColor) -> Void

    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            TypeIcon(symbol: icon, size: 17)
                .foregroundStyle(colorName.color)
                .frame(width: 26, height: 26)
                .background(Theme.chip)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 8), count: 5), spacing: 8) {
                    ForEach(Theme.pickerIcons, id: \.self) { choice in
                        Button {
                            onChange(choice, colorName)
                        } label: {
                            TypeIcon(symbol: choice, size: 17)
                                .foregroundStyle(icon == choice ? Theme.onFill : Theme.textPrimary)
                                .frame(width: 34, height: 34)
                                .background(icon == choice ? colorName.color : Theme.chip)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(Theme.pickerColors, id: \.self) { choice in
                        Button {
                            onChange(icon, choice)
                        } label: {
                            Circle()
                                .fill(choice.color)
                                .frame(width: 24, height: 24)
                                .overlay {
                                    if colorName == choice {
                                        Circle().strokeBorder(Color.white, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(14)
        }
    }
}
