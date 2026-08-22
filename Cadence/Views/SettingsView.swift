import EventKit
import SwiftUI

struct SettingsView: View {
    @Bindable var state: AppState
    @State private var showResetTodayConfirm = false
    @State private var showResetLifetimeConfirm = false
    @State private var deleteTargetId: String?
    @State private var isCloseHovered = false

    var body: some View {
        VStack(spacing: 0) {
            // Fixed header so the title and close button are always reachable,
            // even after scrolling deep into settings.
            settingsHeader

            ScrollView {
                VStack(alignment: .leading, spacing: 48) {
                    // Appearance section
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Appearance")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 2)

                        Picker("", selection: $state.appearanceMode) {
                            ForEach(AppearanceMode.allCases, id: \.self) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    // Work Day section
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Work Day")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 2)

                        HStack(spacing: 24) {
                            HStack(spacing: 8) {
                                Image(systemName: "briefcase.fill")
                                    .foregroundStyle(.secondary)
                                Text("Start")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                DatePicker("", selection: workdayStartBinding, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                            }

                            HStack(spacing: 8) {
                                Image(systemName: "house.fill")
                                    .foregroundStyle(.secondary)
                                Text("End")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                DatePicker("", selection: workdayEndBinding, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                            }
                        }

                        Text("Marked on the clock with the briefcase and house icons.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }

                    // Sleep section
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sleep")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 2)

                        HStack(spacing: 24) {
                            HStack(spacing: 8) {
                                Image(systemName: "sun.max.fill")
                                    .foregroundStyle(.orange)
                                Text("Wake")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                DatePicker("", selection: wakeBinding, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                            }

                            HStack(spacing: 8) {
                                Image(systemName: "moon.fill")
                                    .foregroundStyle(.indigo)
                                Text("Sleep")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                DatePicker("", selection: sleepBinding, displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                            }
                        }

                        Text("When you plan to wake and sleep — shown as the sun and moon on the clock.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }

                    // Session Types section
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Session Types")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            Spacer()

                            Button {
                                state.sessionTypeStore.add(
                                    name: "New Type",
                                    icon: "star",
                                    colorName: .blue
                                )
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus")
                                        .font(.caption2.weight(.semibold))
                                    Text("Add Session Type")
                                        .font(.caption.weight(.medium))
                                }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.blue)
                        }
                        .padding(.bottom, 2)

                        ForEach(state.sessionTypeStore.orderedTypes) { config in
                            SessionTypeConfigRow(
                                config: config,
                                store: state.sessionTypeStore,
                                canDelete: state.sessionTypeStore.types.count > 1,
                                isActive: state.selectedTypeId == config.id,
                                onDelete: { deleteTargetId = config.id }
                            )
                        }
                    }

                    // Calendars section
                    CalendarsSection(calendarService: state.calendarService)

                    // Blocked Websites section
                    BlockedSitesSection(blocker: state.websiteBlocker, sessionTypeStore: state.sessionTypeStore)

                    // Data section
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Data")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 2)

                        Button {
                            showResetTodayConfirm = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.subheadline)
                                Text("Reset Today's Stats")
                                    .font(.subheadline)
                                Spacer()
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .padding(.horizontal, 12)
                            .background(Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)

                        Button {
                            showResetLifetimeConfirm = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "trash")
                                    .font(.subheadline)
                                    .foregroundStyle(.red)
                                Text("Reset Lifetime Stats")
                                    .font(.subheadline)
                                    .foregroundStyle(.red)
                                Spacer()
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .padding(.horizontal, 12)
                            .background(Color.red.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }

                    // Lifetime stats section
                    StatsGrid(title: "Lifetime", stats: state.statsStore.lifetime, sessionTypeStore: state.sessionTypeStore, showGoals: false)
                }
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 24)
                .padding(.vertical, 40)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Reset Today's Stats", isPresented: $showResetTodayConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                state.statsStore.resetTodayStats()
            }
        } message: {
            Text("This will clear all sessions and stats for today. This cannot be undone.")
        }
        .alert("Reset Lifetime Stats", isPresented: $showResetLifetimeConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                state.statsStore.resetLifetimeStats()
            }
        } message: {
            Text("This will permanently delete all stats across all days. This cannot be undone.")
        }
        .alert("Delete Session Type", isPresented: Binding(
            get: { deleteTargetId != nil },
            set: { if !$0 { deleteTargetId = nil } }
        )) {
            Button("Cancel", role: .cancel) { deleteTargetId = nil }
            Button("Delete", role: .destructive) {
                if let id = deleteTargetId {
                    if state.selectedTypeId == id {
                        state.selectedTypeId = state.sessionTypeStore.types.first(where: { $0.id != id })?.id ?? "focus"
                    }
                    state.sessionTypeStore.delete(id: id)
                    deleteTargetId = nil
                }
            }
        } message: {
            Text("This session type will be removed from settings and the starting screen. Historical stats will still display.")
        }
    }

    // MARK: - Header

    private var settingsHeader: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.title3.weight(.semibold))

                Spacer()

                Button {
                    state.currentScreen = state.activeSession != nil ? .active : .starting
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(isCloseHovered ? Color.secondary.opacity(0.1) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .onHover { isCloseHovered = $0 }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)

            Divider()
        }
        .background(.bar)
    }

    // MARK: - Wake/sleep bindings

    private var workdayStartBinding: Binding<Date> {
        minutesBinding(get: { state.workdayStartMinutes }, set: { state.workdayStartMinutes = $0 })
    }

    private var workdayEndBinding: Binding<Date> {
        minutesBinding(get: { state.workdayEndMinutes }, set: { state.workdayEndMinutes = $0 })
    }

    private var wakeBinding: Binding<Date> {
        minutesBinding(get: { state.wakeMinutes }, set: { state.wakeMinutes = $0 })
    }

    private var sleepBinding: Binding<Date> {
        minutesBinding(get: { state.sleepMinutes }, set: { state.sleepMinutes = $0 })
    }

    /// Bridges an "minutes from midnight" Int to the `Date` a `DatePicker`
    /// wants, keeping only the hour/minute components.
    private func minutesBinding(get: @escaping () -> Int, set: @escaping (Int) -> Void) -> Binding<Date> {
        Binding(
            get: {
                let minutes = get()
                return Calendar.current.date(
                    bySettingHour: minutes / 60,
                    minute: minutes % 60,
                    second: 0,
                    of: Date()
                ) ?? Date()
            },
            set: { newDate in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                set((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
            }
        )
    }
}

private struct CalendarsSection: View {
    @Bindable var calendarService: CalendarService

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Calendars")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)

            Text("Choose which calendars Cadence should read events from. Uncheck calendars you don't want considered in your auto-mode schedule.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            let calendars = calendarService.availableCalendars()
            if calendars.isEmpty {
                Text(calendarService.hasAccess ? "No calendars found." : "Grant calendar access to choose calendars.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            } else {
                VStack(spacing: 4) {
                    ForEach(calendars, id: \.calendarIdentifier) { cal in
                        CalendarToggleRow(calendar: cal, calendarService: calendarService)
                    }
                }
                .padding(.top, 4)
            }
        }
    }
}

private struct CalendarToggleRow: View {
    let calendar: EKCalendar
    @Bindable var calendarService: CalendarService

    private var dotColor: Color {
        Color(cgColor: calendar.cgColor) ?? .gray
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { calendarService.isCalendarEnabled(calendar) },
            set: { _ in calendarService.toggleCalendar(calendar) }
        )
    }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(calendar.title)
                    .font(.subheadline)
                    .lineLimit(1)
                Text(calendar.source.title)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

private struct BlockedSitesSection: View {
    @Bindable var blocker: WebsiteBlocker
    @Bindable var sessionTypeStore: SessionTypeStore
    @State private var newSite: String = ""
    @FocusState private var inputFocused: Bool

    private struct BlockableType: Identifiable {
        let id: String
        let name: String
        let icon: String
        let color: Color
    }

    private var blockableTypes: [BlockableType] {
        var list: [BlockableType] = sessionTypeStore.orderedTypes.map {
            BlockableType(id: $0.id, name: $0.name, icon: $0.icon, color: $0.color)
        }
        list.append(BlockableType(id: "meeting", name: "Meeting", icon: "person.2", color: .cyan))
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Blocked Websites")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)

            Text("These sites redirect to a blocked page while a session of an enabled type is active.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            SafariAccessRow(blocker: blocker)
                .padding(.top, 8)

            Text("Chrome needs the bundled extension, installed once: open chrome://extensions, turn on Developer mode, and Load unpacked from the chrome-extension folder.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.top, 8)

            Text("Block during these session types")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, 12)

            VStack(spacing: 4) {
                ForEach(blockableTypes) { type in
                    HStack(spacing: 8) {
                        Image(systemName: type.icon)
                            .font(.caption2)
                            .foregroundStyle(type.color)
                            .frame(width: 16)
                        Text(type.name)
                            .font(.subheadline)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { blocker.shouldBlock(typeId: type.id) },
                            set: { blocker.setBlocking($0, for: type.id) }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(.bottom, 8)

            HStack(spacing: 8) {
                TextField("e.g. twitter.com", text: $newSite)
                    .textFieldStyle(.roundedBorder)
                    .focused($inputFocused)
                    .onSubmit { commitNewSite() }

                Button("Add") { commitNewSite() }
                    .disabled(WebsiteBlocker.normalize(newSite) == nil)
            }

            if blocker.blockedSites.isEmpty {
                Text("No sites blocked yet.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            } else {
                VStack(spacing: 4) {
                    ForEach(blocker.blockedSites, id: \.self) { site in
                        HStack {
                            Image(systemName: "globe")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(site)
                                .font(.subheadline)
                            Spacer()
                            Button {
                                blocker.removeSite(site)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.plain)
                            .help("Remove")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.secondary.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func commitNewSite() {
        let site = newSite
        newSite = ""
        inputFocused = true
        blocker.addSite(site)
    }
}

/// Safari blocking rides on Apple Events, so it needs the one-time Automation
/// grant. Without it the blocklist silently does nothing in Safari.
private struct SafariAccessRow: View {
    @Bindable var blocker: WebsiteBlocker

    private var icon: (name: String, color: Color) {
        switch blocker.safariAccess {
        case .granted: ("checkmark.circle.fill", .green)
        case .denied: ("exclamationmark.triangle.fill", .orange)
        default: ("safari", .secondary)
        }
    }

    private var message: String {
        switch blocker.safariAccess {
        case .granted: "Safari blocking is ready."
        case .denied: "Cadence isn't allowed to control Safari. Turn it on in Privacy & Security → Automation."
        case .notDetermined: "Safari needs a one-time permission to let Cadence redirect blocked tabs."
        case .safariNotRunning: "Open Safari to finish setting up Safari blocking."
        case .unknown: "Checking Safari access…"
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon.name)
                .font(.caption)
                .foregroundStyle(icon.color)
                .frame(width: 16)

            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if blocker.safariAccess == .notDetermined || blocker.safariAccess == .denied {
                Button(blocker.safariAccess == .denied ? "Open Settings" : "Allow") {
                    blocker.requestSafariAccess()
                }
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task { blocker.refreshSafariAccess() }
    }
}

private struct SessionTypeConfigRow: View {
    let config: SessionTypeConfig
    let store: SessionTypeStore
    let canDelete: Bool
    let isActive: Bool
    let onDelete: () -> Void

    @State private var showIconPicker = false
    @State private var editIcon: String = ""
    @State private var editColor: NamedColor = .blue
    @State private var isHovered = false

    private var name: String { config.name }
    private var dailyGoalText: String { config.dailyGoalMinutes > 0 ? "\(config.dailyGoalMinutes)" : "" }
    private var musicEnabled: Bool { config.musicEnabled }
    private var playlist: String { config.musicPlaylist }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header: icon + name + delete
            HStack(spacing: 8) {
                Button {
                    editIcon = config.icon
                    editColor = config.colorName
                    showIconPicker = true
                } label: {
                    Image(systemName: config.icon)
                        .font(.caption)
                        .foregroundStyle(config.color)
                        .frame(width: 24, height: 24)
                        .background(isHovered ? config.color.opacity(0.15) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }
                .popover(isPresented: $showIconPicker) {
                    SFSymbolPicker(
                        selectedSymbol: $editIcon,
                        selectedColor: $editColor
                    ) {
                        var updated = config
                        updated.icon = editIcon
                        updated.colorName = editColor
                        store.update(updated)
                        showIconPicker = false
                    }
                }

                TextField("Name", text: Binding(
                    get: { name },
                    set: {
                        var updated = config
                        updated.name = $0
                        store.update(updated)
                    }
                ))
                .font(.subheadline.weight(.medium))
                .textFieldStyle(.plain)

                Spacer()

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .opacity(canDelete && !isActive ? 1 : 0.3)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(!canDelete || isActive)
                .help(!canDelete ? "Must have at least one session type." : isActive ? "Can't delete, session type is currently active." : "")
            }
            .padding(.bottom, 10)

            // Properties grid: label column | input column
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                GridRow {
                    Text("Sit/Stand tracking")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.leading)
                    Toggle("", isOn: Binding(
                        get: { config.sitStandEnabled },
                        set: {
                            var updated = config
                            updated.sitStandEnabled = $0
                            store.update(updated)
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .gridColumnAlignment(.leading)
                }

                GridRow {
                    Text("Daily goal")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        TextField("0", text: Binding(
                            get: { dailyGoalText },
                            set: {
                                var updated = config
                                updated.dailyGoalMinutes = Int($0) ?? 0
                                store.update(updated)
                            }
                        ))
                        .font(.caption)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 50)
                        Text("min")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                GridRow {
                    Text("Play music")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle("", isOn: Binding(
                        get: { musicEnabled },
                        set: {
                            var updated = config
                            updated.musicEnabled = $0
                            store.update(updated)
                        }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                }

                if musicEnabled {
                    GridRow {
                        Text("Playlist")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Playlist name", text: Binding(
                            get: { playlist },
                            set: {
                                var updated = config
                                updated.musicPlaylist = $0
                                store.update(updated)
                            }
                        ))
                        .font(.caption)
                        .textFieldStyle(.roundedBorder)
                    }
                }
            }
            .padding(.leading, 32)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
