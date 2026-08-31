import SwiftUI

/// The full-screen panel for starting (or switching to) a session: type,
/// length, or an "until…" target (a time, or the next calendar event's
/// bounds).
struct NewSessionSheet: View {
    @Bindable var state: AppState

    private var isSwitching: Bool { state.activeSession != nil }

    /// Selected chips and the primary button wear the chosen type's color, so
    /// the panel reads as that type before the session even starts. Falls back
    /// to the accent if the selected id has no config (e.g. one just deleted).
    private var tint: Color {
        state.sessionTypeStore.config(for: state.selectedTypeId)?.color ?? Theme.accent
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(isSwitching ? "Switch Session" : "New Session")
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
            .sheetContentWidth()

            Rectangle().fill(Theme.divider).frame(height: 1)

            ScrollView {
                sections
                    .padding(.horizontal, 24)
                    .padding(.vertical, 24)
                    .sheetContentWidth()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .onAppear { state.refreshUntilTimeIfStale() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SheetFooter(
                primaryLabel: isSwitching ? "Switch Session" : "Start Session",
                primaryEnabled: state.resolvedDuration() > 0,
                showArrow: true,
                tint: tint,
                onCancel: { state.activePanel = nil },
                onPrimary: { state.startSession() }
            )
        }
    }

    /// Internal (not private) so snapshots can render it directly — the
    /// sheet's ScrollView draws blank under ImageRenderer.
    var sections: some View {
        VStack(alignment: .leading, spacing: 0) {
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

            sectionLabel("or, until…", detail: untilDetail)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sectionLabel(_ text: String, detail: String? = nil) -> some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
            if let detail {
                Text(detail)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .padding(.bottom, 12)
    }

    /// How long an "until…" choice actually works out to. A clock time counts
    /// to its next occurrence, so this is what says whether 2:30 means an hour
    /// from now or the same time tomorrow.
    private var untilDetail: String? {
        guard state.isUntilTimeActive || state.isUntilNextEventActive
            || state.isUntilEndOfEventActive else { return nil }
        let seconds = state.resolvedDuration()
        guard seconds > 0 else { return nil }
        return TimeFormatting.shortDuration(seconds)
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
            .background(selected ? tint : Theme.chip)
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
                .background(selected ? tint : Theme.chip)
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
        .background(selected ? tint : Theme.chip)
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
            .background(isActive ? tint : Theme.chip)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
    }
}
