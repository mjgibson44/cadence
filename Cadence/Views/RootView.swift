import SwiftUI

struct RootView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header

            // One header rule for every mode, so the pages stay consistent.
            Rectangle().fill(Theme.divider).frame(height: 1)

            Group {
                switch state.mode {
                case .day: DayView(state: state)
                case .fourteenDay: SummaryView(state: state, kind: .fourteenDay, trailingDays: 14)
                case .thirtyDay: SummaryView(state: state, kind: .thirtyDay, trailingDays: 30)
                case .allTime: SummaryView(state: state, kind: .allTime, trailingDays: nil)
                case .habit: HabitView(state: state)
                }
            }

            // The bar rides under every page, running or not: the session
            // when there is one, and what to start when there isn't.
            ActiveSessionBar(state: state)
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
            case .activeSession:
                ActiveSessionScreen(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .search:
                SearchSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            #if os(macOS)
            case .morning:
                MorningSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .wrapUp:
                WrapUpSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            #endif
            case .none:
                EmptyView()
            }
        }
        .overlay(alignment: .top) {
            if state.isAddMenuOpen {
                AddMenuDropdown(state: state)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: state.isAddMenuOpen)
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
        .overlay {
            // Above everything, including the reflection prompt: on a first
            // run there is nothing behind it worth reaching.
            if state.isOnboarding {
                OnboardingView(state: state)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.pendingReflection?.entryId)
        .animation(.easeInOut(duration: 0.25), value: state.isOnboarding)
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
            state.catchUpToToday()
            state.statsStore.ensureToday()
            state.syncService.sync()
            state.refreshCalendar()
            #if os(macOS)
            // Coming back to the app on a morning not yet started opens on
            // the plan for it.
            state.presentMorningIfDue()
            #endif
        }
    }

    private var panelAnimationKey: Int {
        switch state.activePanel {
        case .none: 0
        case .newSession: 1
        case .habitEntry: 2
        case .sleepEntry: 3
        case .settings: 4
        case .activeSession: 5
        case .search: 6
        #if os(macOS)
        case .morning: 7
        case .wrapUp: 8
        #endif
        }
    }

    /// The tab row: the periods, then everything that isn't about the page
    /// below — the search over every day at once, the add menu, and settings.
    /// They live here rather than on a second row because only the Day page
    /// has a second row left to put them on.
    ///
    /// Its labels start on the same gutter as the content under them — the
    /// tabs carry a chip the rest of the header doesn't, so their boxes are
    /// pulled back out to put the text, not the chip, on the gutter.
    private var header: some View {
        HStack(spacing: ModeTab.gap) {
            ForEach(AppMode.tabs) { mode in
                ModeTab(label: mode.label, isSelected: state.mode == mode) {
                    state.mode = mode
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                IconButton(symbol: "magnifyingglass", size: DateNavBar.iconSize,
                           box: DateNavBar.buttonBox, hit: DateNavBar.buttonHit) {
                    state.activePanel = .search
                }
                .keyboardShortcut("f", modifiers: .command)
                .help("Search")
                AddMenuButton(state: state)
                IconButton(symbol: "gearshape", size: DateNavBar.iconSize,
                           box: DateNavBar.buttonBox, hit: DateNavBar.buttonHit) {
                    state.activePanel = .settings
                }
                .help("Settings")
            }
            // The row is inset for the tabs' chips, not for a button: push
            // the last box back out so its icon sits on the gutter the
            // content below keeps.
            .padding(.trailing, ModeTab.horizontalPadding - DateNavBar.edgeInset)
        }
        .padding(.horizontal, 20 - ModeTab.horizontalPadding)
        .frame(height: DateNavBar.height)
    }
}

/// One of the header's mode tabs: the selected mode is white on a chip, the
/// rest are quiet text, and hovering one previews that chip.
private struct ModeTab: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    static let horizontalPadding: CGFloat = 10
    /// Kept tight so the padded chips still read as ~18pt apart.
    static let gap: CGFloat = 2

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                // Not fixedSize: on a phone four tabs are wider than the
                // screen, and refusing to shrink made the whole layout
                // overflow rather than just the header.
                .minimumScaleFactor(0.7)
                .foregroundStyle(isSelected || isHovered ? Theme.textPrimary : Theme.textSecondary)
                .padding(.horizontal, Self.horizontalPadding)
                .padding(.vertical, 7)
                .background(isSelected ? Theme.chip : (isHovered ? Theme.chipPressed.opacity(0.5) : .clear))
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                // The chip is shorter than the row it sits in; the tap isn't,
                // so a thumb landing above or below it still switches tab.
                .frame(height: DateNavBar.buttonHit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
