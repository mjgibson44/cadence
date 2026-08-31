import SwiftUI

struct RootView: View {
    @Bindable var state: AppState

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 20)

                // One header rule for every mode, so the pages stay consistent.
                Rectangle().fill(Theme.divider).frame(height: 1)

                switch state.mode {
                case .day: DayView(state: state)
                case .summary: WeekView(state: state)
                case .habit: HabitView(state: state)
                case .sleep: SleepView(state: state)
                }
            }

            // Bottom entry panels slide over the mode's bottom bar.
            switch state.activePanel {
            case .newSession:
                NewSessionSheet(state: state)
                    .transition(.move(edge: .bottom))
            case .settings, .none:
                EmptyView()
            }
        }
        .overlay {
            if state.activePanel == .settings {
                SettingsSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            // Above Settings deliberately: a session can end while Settings is
            // open, and the prompt is the thing that needs answering.
            if let pending = state.pendingReflection {
                SessionReflectionSheet(state: state, pending: pending)
                    // A fresh identity per session, so the chips and note from
                    // the last one don't carry over into the next.
                    .id(pending.entryId)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.pendingReflection?.entryId)
        .background(Theme.background)
        // Belt and braces: a child that insists on being too wide should be
        // clipped, not allowed to drag the whole layout off both edges.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        // Applied *after* the clip: inside it, the safe-area expansion was
        // clipped straight back off and the status bar stayed black.
        .background(Theme.background.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.2), value: panelAnimationKey)
        // A resizable window needs a floor; a phone screen is the size it is.
        // Forcing 420pt onto a 393pt device pushed the content off both edges.
        #if os(macOS)
        .frame(minWidth: Constants.UI.minWindowWidth, minHeight: Constants.UI.minWindowHeight)
        #endif
        .onAppear { state.onAppear() }
        .onReceive(NotificationCenter.default.publisher(for: Constants.becameActiveNotification)) { _ in
            state.statsStore.ensureToday()
            state.syncService.sync()
            state.calendarService.refreshNextEvent()
        }
    }

    private var panelAnimationKey: Int {
        switch state.activePanel {
        case .none: 0
        case .newSession: 1
        case .settings: 2
        }
    }

    private var header: some View {
        // On a phone the tabs, date and gear don't all fit. Rather than
        // truncating the date to "A(", drop it and keep the tabs legible.
        ViewThatFits(in: .horizontal) {
            headerRow(showDate: true)
            headerRow(showDate: false)
        }
    }

    private func headerRow(showDate: Bool) -> some View {
        HStack(spacing: 18) {
            HStack(spacing: ModeTab.gap) {
                ForEach(AppMode.allCases) { mode in
                    ModeTab(label: mode.label, isSelected: state.mode == mode) {
                        state.mode = mode
                    }
                }
            }
            // The tabs and the gear carry hover padding the rest of the
            // header doesn't, so pull their boxes back out to keep the text
            // and icon aligned with the 20pt page gutter below.
            .padding(.leading, -ModeTab.horizontalPadding)

            Spacer(minLength: 8)

            if showDate {
                Text(Date().formatted(.dateTime.month(.abbreviated).day()))
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(Theme.textSecondary)
            }

            // The two icons keep their own hover boxes touching rather than
            // sitting 18pt apart like the header's other items.
            HStack(spacing: 0) {
                IconMenuButton(symbol: "plus", size: 17, help: "Add an entry") {
                    Button {
                        state.beginNewEntry()
                    } label: {
                        Label("Regular Entry", systemImage: "square.and.pencil")
                    }
                    Button {
                        state.beginNewEntry(kind: .food)
                    } label: {
                        Label("Food Entry", systemImage: "fork.knife")
                    }
                }
                IconButton(symbol: "gearshape", size: 17) {
                    state.activePanel = .settings
                }
            }
            .padding(.trailing, -6)
        }
    }
}

/// One of the header's mode tabs: the selected mode is white with an
/// underline, and any tab picks up a chip background while hovered.
private struct ModeTab: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    static let horizontalPadding: CGFloat = 8
    /// Kept tight so the padded hover boxes still read as ~18pt apart.
    static let gap: CGFloat = 4

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
                // Not fixedSize: on a phone the four tabs plus the date and
                // gear are wider than the screen, and refusing to shrink made
                // the whole layout overflow rather than just the header.
                .minimumScaleFactor(0.7)
                .foregroundStyle(isSelected || isHovered ? Theme.textPrimary : Theme.textSecondary)
                .overlay(alignment: .bottom) {
                    if isSelected {
                        Rectangle()
                            .fill(Theme.textPrimary)
                            .frame(height: 2)
                            .offset(y: 6)
                    }
                }
                .padding(.horizontal, Self.horizontalPadding)
                .padding(.vertical, 9)
                .background(isHovered ? Theme.chip : .clear)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
