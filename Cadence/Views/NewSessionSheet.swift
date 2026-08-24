import SwiftUI

/// The bottom panel for starting (or switching to) a session: type, length,
/// or an "until…" target (a time, or the next calendar event's bounds).
struct NewSessionSheet: View {
    @Bindable var state: AppState

    private var isSwitching: Bool { state.activeSession != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(isSwitching ? "Switch Session" : "New Session")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .scalableTitle()
                Spacer(minLength: 8)
                Button {
                    state.activePanel = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 24)

            sectionLabel("Type")
            FlowLayout(spacing: 10) {
                ForEach(state.sessionTypeStore.orderedTypes) { config in
                    typeChip(config)
                }
            }
            .padding(.bottom, 24)

            sectionLabel("Length")
            FlowLayout(spacing: 10) {
                ForEach(Constants.Duration.sessionPresets, id: \.self) { minutes in
                    lengthChip(minutes)
                }
            }
            .padding(.bottom, 24)

            sectionLabel("or, until…")
            FlowLayout(spacing: 10) {
                untilTimeChip
                if let next = state.calendarService.nextEvent {
                    eventChip(prefix: "Start of", title: next.title ?? "Next event",
                              isActive: state.isUntilNextEventActive) {
                        state.enterUntilNextEvent()
                    }
                }
                if let ending = state.calendarService.untilEndOfEvent {
                    eventChip(prefix: "End of", title: ending.title ?? "Event",
                              isActive: state.isUntilEndOfEventActive) {
                        state.enterUntilEndOfEvent()
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background)
        .overlay(alignment: .top) { Rectangle().fill(Theme.divider).frame(height: 1) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SheetFooter(
                primaryLabel: isSwitching ? "Switch Session" : "Start Session",
                primaryEnabled: state.resolvedDuration() > 0,
                showArrow: true,
                onCancel: { state.activePanel = nil },
                onPrimary: { state.startSession() }
            )
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 17))
            .foregroundStyle(Theme.textSecondary)
            .padding(.bottom, 12)
    }

    private func typeChip(_ config: SessionTypeConfig) -> some View {
        let selected = state.selectedTypeId == config.id
        return Button {
            state.selectedTypeId = config.id
        } label: {
            HStack(spacing: 8) {
                TypeIcon(symbol: config.icon, size: 16)
                Text(config.name)
                    .font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(selected ? Theme.onFill : Theme.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(selected ? Theme.accent : Theme.chip)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
    }

    private func lengthChip(_ minutes: Int) -> some View {
        let selected = state.durationMinutes == minutes && !state.isUntilTimeActive
            && !state.isUntilNextEventActive && !state.isUntilEndOfEventActive
        return Button {
            state.selectPreset(minutes)
        } label: {
            Text("\(minutes)")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(selected ? Theme.onFill : Theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(selected ? Theme.accent : Theme.chip)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
    }

    private var untilTimeChip: some View {
        let selected = state.isUntilTimeActive
        // Not a single Button: the embedded picker must stay clickable, so the
        // label part selects the mode and the field edits the time.
        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Time")
                    .font(.system(size: 16))
                    .foregroundStyle(selected ? Theme.onFill.opacity(0.7) : Theme.textSecondary)
                TypeIcon(symbol: "clock", size: 15)
                    .foregroundStyle(selected ? Theme.onFill : Theme.textPrimary)
            }
            .contentShape(Rectangle())
            .onTapGesture { state.enterUntilTime() }
            DatePicker("", selection: Binding(
                get: { state.untilTime },
                set: { newValue in
                    state.untilTime = newValue
                    state.enterUntilTime()
                }
            ), displayedComponents: .hourAndMinute)
                .labelsHidden()
                #if os(macOS)
                .datePickerStyle(.field)
                #else
                .datePickerStyle(.compact)
                #endif
                .frame(width: 68)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(selected ? Theme.accent : Theme.chip)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private func eventChip(prefix: String, title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(prefix)
                    .font(.system(size: 16))
                    .foregroundStyle(isActive ? Theme.onFill.opacity(0.7) : Theme.textSecondary)
                TypeIcon(symbol: "calendar", size: 15)
                    .foregroundStyle(isActive ? Theme.onFill : Theme.textPrimary)
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isActive ? Theme.onFill : Theme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(isActive ? Theme.accent : Theme.chip)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
    }
}
