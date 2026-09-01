import SwiftUI

struct RootView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 20)

            // One header rule for every mode, so the pages stay consistent.
            Rectangle().fill(Theme.divider).frame(height: 1)

            switch state.mode {
            case .day: DayView(state: state)
            case .week: WeekView(state: state)
            case .habit: HabitView(state: state)
            }

            // The running session rides under every page; when idle, only the
            // Day page keeps the bar, with the recommendation.
            ActiveSessionBar(state: state, showsIdleRow: state.mode == .day)
        }
        .overlay {
            // Every panel opens full screen over the page.
            switch state.activePanel {
            case .newSession:
                NewSessionSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .habitEntry:
                HabitEntrySheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .sleepEntry:
                SleepEntrySheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .settings:
                SettingsSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .none:
                EmptyView()
            }
        }
        .overlay {
            // Above the panels deliberately: a session can end while one is
            // open, and the prompt is the thing that needs answering.
            if let pending = state.pendingReflection {
                SessionReflectionSheet(state: state, pending: pending)
                    // A fresh identity per session, so the answers and note
                    // from the last one don't carry over into the next.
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
        case .habitEntry: 2
        case .sleepEntry: 3
        case .settings: 4
        }
    }

    private var header: some View {
        HStack(spacing: 18) {
            HStack(spacing: ModeTab.gap) {
                ForEach(AppMode.allCases) { mode in
                    ModeTab(label: mode.label, isSelected: state.mode == mode) {
                        state.mode = mode
                    }
                }
            }
            // The tabs and the icons carry hover padding the rest of the
            // header doesn't, so pull their boxes back out to keep the text
            // and icons aligned with the 20pt page gutter below.
            .padding(.leading, -ModeTab.horizontalPadding)

            Spacer(minLength: 8)

            // The two icons keep their own hover boxes touching rather than
            // sitting 18pt apart like the header's other items.
            HStack(spacing: 0) {
                AddMenuButton(state: state)
                IconButton(symbol: "gearshape", size: 17) {
                    state.activePanel = .settings
                }
            }
            .padding(.trailing, -6)
        }
    }
}

/// The header's +: a dropdown of the four things worth adding, each colored
/// the way it appears in the day list.
private struct AddMenuButton: View {
    let state: AppState
    @State private var isOpen = false
    @State private var isHovered = false

    /// The edge that makes the menu drop *down* from the +. The same value
    /// means opposite things per platform: macOS reads it as the anchor edge
    /// the popover hangs from (.bottom = below), iOS as the popover's arrow
    /// direction (.bottom = arrow down = menu above — clipped by the top of
    /// the phone).
    #if os(iOS)
    private static let downwardEdge = Edge.top
    #else
    private static let downwardEdge = Edge.bottom
    #endif

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            TypeIcon(symbol: "plus", size: 17)
                .foregroundStyle(isHovered || isOpen ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: 28, height: 28)
                .background(isHovered || isOpen ? Theme.chip : .clear)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Add an entry")
        .popover(isPresented: $isOpen, arrowEdge: Self.downwardEdge) {
            VStack(alignment: .leading, spacing: 2) {
                row(verb: "Add Entry", name: "Sleep", icon: "moon", color: Theme.nightBright) {
                    state.openSleepEntry()
                }
                row(verb: "Add Entry", name: "Habit", icon: "face.smiling", color: Theme.typePurple) {
                    state.activePanel = .habitEntry
                }
                row(verb: "Start", name: "Session", icon: "cursorarrow", color: Theme.accent) {
                    state.beginSessionFromMenu()
                }
                row(verb: "Add Entry", name: "Mood", icon: "heart", color: Theme.mood) {
                    state.beginNewEntry()
                }
                row(verb: "Add Entry", name: "Food", icon: "drop", color: Theme.food) {
                    state.beginNewEntry(kind: .food)
                }
            }
            .padding(8)
            #if os(iOS)
            .presentationCompactAdaptation(.popover)
            #endif
        }
    }

    private func row(verb: String, name: String, icon: String, color: Color,
                     action: @escaping () -> Void) -> some View {
        MenuRow(verb: verb, name: name, icon: icon, color: color) {
            isOpen = false
            action()
        }
    }
}

/// One + menu row: the quiet verb in a fixed column, then the entry kind in
/// its own color, so the four rows read as one aligned table.
private struct MenuRow: View {
    let verb: String
    let name: String
    let icon: String
    let color: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Text(verb)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 74, alignment: .leading)
                HStack(spacing: 8) {
                    TypeIcon(symbol: icon, size: 15)
                    Text(name)
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(color)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(isHovered ? Theme.chip : .clear)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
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
                // Not fixedSize: on a phone the tabs plus the icons are wider
                // than the screen, and refusing to shrink made the whole
                // layout overflow rather than just the header.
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
