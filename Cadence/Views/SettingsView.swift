import SwiftUI

struct SettingsView: View {
    @Bindable var state: AppState
    @State private var showResetTodayConfirm = false
    @State private var showResetLifetimeConfirm = false
    @State private var deleteTargetId: String?
    @State private var isCloseHovered = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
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
                    // Auto Mode section
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Auto Mode")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 2)

                        Toggle("Enable Auto Mode", isOn: $state.autoModeEnabled)
                            .toggleStyle(.switch)

                        Text("Automatically generates and runs a daily schedule based on your goals and calendar.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)

                        if state.autoModeEnabled {
                            HStack(spacing: 8) {
                                Text("End of day")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                Picker("Hour", selection: $state.autoModeEndHour) {
                                    ForEach(6..<23) { hour in
                                        Text("\(hour > 12 ? hour - 12 : hour):00 \(hour >= 12 ? "PM" : "AM")").tag(hour)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 110)
                            }
                        }
                    }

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
            .padding(.horizontal, 160)
            .padding(.vertical, 40)
        }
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
