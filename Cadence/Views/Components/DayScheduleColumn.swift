import SwiftUI

/// Inline-able schedule view (no outer ScrollView/background). Designed to
/// be embedded inside another scrolling container.
struct DayScheduleSection: View {
    @Bindable var state: AppState
    @State private var expandedEntryID: UUID?

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Today's Schedule")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    state.generateDaySchedule()
                    expandedEntryID = nil
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption2.weight(.semibold))
                        Text("Regenerate")
                            .font(.caption.weight(.medium))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.blue)
            }
            .padding(.bottom, 2)

            if let schedule = state.daySchedule, !schedule.entries.isEmpty {
                VStack(spacing: 4) {
                    ForEach(Array(schedule.entries.enumerated()), id: \.element.id) { idx, entry in
                        ScheduleEntryItem(
                            state: state,
                            entry: entry,
                            isActive: state.isAutoModeRunning && idx == schedule.currentIndex && state.activeSession != nil,
                            isExpanded: expandedEntryID == entry.id,
                            onTap: {
                                expandedEntryID = (expandedEntryID == entry.id) ? nil : entry.id
                            }
                        )
                    }
                }
            } else {
                Text("No schedule yet.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
            }
        }
        .padding(.bottom, 16)
    }
}

private struct ScheduleEntryItem: View {
    @Bindable var state: AppState
    let entry: ScheduleEntry
    let isActive: Bool
    let isExpanded: Bool
    let onTap: () -> Void

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f
    }()

    private var config: SessionTypeConfig? {
        state.sessionTypeStore.config(for: entry.typeId)
    }

    private var isCalendarEvent: Bool { entry.source == .calendarEvent }

    private var entryColor: Color {
        if isCalendarEvent { return .secondary }
        return config?.color ?? .blue
    }

    private var icon: String {
        if isCalendarEvent { return "calendar" }
        return config?.icon ?? "clock"
    }

    private var title: String {
        if isCalendarEvent { return entry.eventTitle ?? "Meeting" }
        return config?.name ?? entry.typeId.capitalized
    }

    @State private var isDropTarget = false

    private var canDrag: Bool { !isCalendarEvent && !isActive }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(entryColor)
                    .frame(width: 3, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.timeFormatter.string(from: entry.startTime))
                        .font(.caption2.weight(.medium).monospacedDigit())
                    Text("\(entry.durationMinutes)m")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .frame(width: 56, alignment: .leading)

                Image(systemName: icon)
                    .font(.caption)
                    .foregroundStyle(entryColor)
                    .frame(width: 16)

                Text(title)
                    .font(.caption.weight(isActive ? .semibold : .medium))
                    .foregroundStyle(isCalendarEvent ? .secondary : .primary)
                    .lineLimit(1)

                Spacer()

                if isActive {
                    Circle()
                        .fill(.green)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture { onTap() }

            if isExpanded {
                Divider()
                    .padding(.horizontal, 8)
                if isCalendarEvent {
                    CalendarEventActions(state: state, entry: entry)
                } else {
                    EntryEditor(state: state, entry: entry, isActive: isActive)
                }
            }
        }
        .background(rowBackground)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .top) {
            if isDropTarget {
                Rectangle()
                    .fill(.blue)
                    .frame(height: 2)
            }
        }
        .draggable(canDrag ? entry.id.uuidString : "") {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(entryColor)
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.2))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .opacity(canDrag ? 1 : 0)
        }
        .dropDestination(for: String.self) { items, _ in
            guard let droppedRaw = items.first,
                  let droppedID = UUID(uuidString: droppedRaw),
                  droppedID != entry.id else {
                return false
            }
            state.reorderScheduleEntry(droppedID, beforeID: entry.id)
            return true
        } isTargeted: { isDropTarget = $0 }
    }

    private var rowBackground: Color {
        if isActive { return entryColor.opacity(0.18) }
        if isExpanded { return Color.secondary.opacity(0.10) }
        return Color.secondary.opacity(0.04)
    }
}

private struct CalendarEventActions: View {
    @Bindable var state: AppState
    let entry: ScheduleEntry

    private var canStart: Bool { entry.endTime > Date() }

    var body: some View {
        HStack {
            Button {
                state.startCalendarEventEarly(entry.id)
            } label: {
                Text("Start now")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
            .disabled(!canStart)
            Spacer()
        }
        .padding(8)
    }
}

private struct TypeChipsRow: View {
    let types: [SessionTypeConfig]
    @Binding var selectedTypeId: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(types) { config in
                    let isSelected = config.id == selectedTypeId
                    Button {
                        selectedTypeId = config.id
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: config.icon)
                                .font(.system(size: 9))
                                .foregroundStyle(isSelected ? .white : config.color)
                            Text(config.name)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(isSelected ? .white : .primary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(isSelected ? config.color : Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct EntryEditor: View {
    @Bindable var state: AppState
    let entry: ScheduleEntry
    let isActive: Bool

    @State private var typeId: String = ""
    @State private var start: Date = Date()
    @State private var end: Date = Date()
    @State private var didLoad = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isActive {
                TypeChipsRow(
                    types: state.sessionTypeStore.orderedTypes,
                    selectedTypeId: $typeId
                )
            }

            HStack(spacing: 6) {
                DatePicker("", selection: $start, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .disabled(isActive)
                Image(systemName: "arrow.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                DatePicker("", selection: $end, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Spacer()
            }

            HStack(spacing: 6) {
                if !isActive {
                    Button {
                        save()
                        state.startScheduledEntry(entry.id)
                    } label: {
                        Text("Start now")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                Button {
                    save()
                } label: {
                    Text(isActive ? "Apply" : "Save")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                Spacer()
            }
        }
        .padding(8)
        .onAppear {
            if !didLoad {
                typeId = entry.typeId
                start = entry.startTime
                end = entry.endTime
                didLoad = true
            }
        }
    }

    private func save() {
        if isActive {
            state.setActiveSessionEnd(end)
        } else {
            state.updateScheduleEntry(id: entry.id, typeId: typeId, start: start, end: end)
        }
    }
}
