import SwiftUI

#if os(macOS)
/// The Mac's window, laid out as the phone is: the page under a bar with its
/// name, Search and Settings in the bar's corner on every page, and floating
/// at the page's foot whatever needs answering, the running session, and
/// Today and Summary as a pair with + on its own beside them. A page Summary's
/// cards open, and Search and Settings themselves, carry the way back in
/// their bar. ⌘F and ⌘, open Search and Settings from anywhere. The phone has
/// its own shell — `PhoneRootView`.
struct RootView: View {
    @Bindable var state: AppState

    var body: some View {
        ZStack {
            if let utility = state.utilityPage {
                VStack(spacing: 0) {
                    WindowTopBar(state: state, title: utility.title, showsUtilities: false) {
                        state.closeUtility()
                    }
                    switch utility {
                    case .search: SearchSheet(state: state, showsHeader: false)
                    case .settings: SettingsSheet(state: state, showsHeader: false)
                    }
                }
                .background(Theme.background)
                .transition(.move(edge: .trailing))
            } else {
                VStack(spacing: 0) {
                    if state.mode == .day {
                        // The Day's strip carries its own bar.
                    } else if state.mode == state.mode.tab {
                        WindowTopBar(state: state, title: state.mode.label)
                    } else {
                        WindowTopBar(state: state, title: state.mode.label) {
                            state.mode = state.mode.tab
                        }
                    }
                    ModePage(state: state, mode: state.mode)
                }
                // Over the page rather than under it, so the page runs to the
                // foot of the window behind the glass, as it does on the phone.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    ActiveSessionBar(state: state)
                }
                .transition(.move(edge: .leading))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: state.utilityPage)
        .background(Theme.background)
        .background {
            // The two everywhere-shortcuts.
            Group {
                Button("Search") { state.openUtility(.search) }
                    .keyboardShortcut("f", modifiers: .command)
                Button("Settings") { state.openUtility(.settings) }
                    .keyboardShortcut(",", modifiers: .command)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
        // Belt and braces: a child that insists on being too wide should be
        // clipped, not allowed to drag the whole layout off both edges.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        // A resizable window needs a floor.
        .frame(minWidth: Constants.UI.minWindowWidth, minHeight: Constants.UI.minWindowHeight)
        .modifier(AppChrome(state: state))
    }
}

/// Today and Summary as a pair in one glass pill — the phone's tabs, in the
/// window.
struct WindowTabPill: View {
    @Bindable var state: AppState

    static let height: CGFloat = 50

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppMode.tabs) { tab in
                WindowTab(tab: tab, isSelected: state.mode.tab == tab) {
                    state.mode = tab
                }
            }
        }
        .padding(4)
        .glassPill()
    }
}

/// One of the pair: its icon over its name, in the accent and on a lighter
/// capsule while it's the page showing — as the phone's bar marks it.
private struct WindowTab: View {
    let tab: AppMode
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: tab == .home ? "square.grid.2x2.fill" : "calendar")
                    .font(.system(size: 15, weight: .semibold))
                Text(tab.label)
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(isSelected ? Theme.accent
                             : (isHovered ? Theme.textPrimary : Theme.textSecondary))
            .frame(width: 72, height: WindowTabPill.height - 8)
            .background {
                if isSelected || isHovered {
                    Capsule().fill(Theme.textPrimary.opacity(isSelected ? 0.12 : 0.06))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(tab.label)
        .keyboardShortcut(tab == .day ? "1" : "2", modifiers: .command)
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The bar over a page, as the phone's navigation bar has it: a round back
/// button on the left where there's somewhere to go back to, the page's name
/// in the middle, and Search and Settings as a pair on the right. ⌘[ goes back
/// too, as it does in any Mac app that pages.
private struct WindowTopBar: View {
    let state: AppState
    let title: String
    var showsUtilities = true
    var onBack: (() -> Void)? = nil
    @State private var isHovered = false

    var body: some View {
        ZStack {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            HStack {
                if let onBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textPrimary.opacity(0.85))
                            .frame(width: GlassIconButton.height, height: GlassIconButton.height)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassPill(in: Circle())
                    .onHover { isHovered = $0 }
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Back")
                    .accessibilityLabel("Back")
                }
                Spacer()
                if showsUtilities {
                    UtilityButtons(state: state)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: DateNavBar.height + 8)
        .background(Theme.background)
    }
}
#endif

/// What every platform's root wears, whatever its shell: the panels that open
/// full screen over the page, the reflection prompt and the first run above
/// them, and the app's comings and goings.
///
/// The Mac lays them over the page. The phone presents them as one full-screen
/// cover instead: its pages sit in the system's tab and navigation
/// controllers, which went on taking touches through anything SwiftUI drew
/// over them — a tap on a panel's button could open the page beneath it.
struct AppChrome: ViewModifier {
    @Bindable var state: AppState

    #if os(iOS)
    /// What the cover last showed, so it still has it to draw on the way down
    /// after the state that raised it has cleared.
    @State private var lastTop: CoverTop?
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .fullScreenCover(isPresented: Binding(
                get: { top != nil },
                set: { if !$0 { state.activePanel = nil } }
            )) {
                cover
                    .preferredColorScheme(.dark)
            }
            .onChange(of: top?.key) { if let top { lastTop = top } }
            .modifier(Lifecycle(state: state))
        #else
        content
            .overlay { panel(state.activePanel) }
            .overlay { reflection }
            .overlay { onboarding }
            .animation(.easeInOut(duration: 0.2), value: state.pendingReflection?.entryId)
            .animation(.easeInOut(duration: 0.25), value: state.isOnboarding)
            .animation(.easeInOut(duration: 0.2), value: Self.panelKey(state.activePanel))
            .modifier(Lifecycle(state: state))
        #endif
    }

    // MARK: - The stack

    /// Above the panels deliberately: a session can end while one is open,
    /// and the prompt is the thing that needs answering.
    @ViewBuilder private var reflection: some View {
        if let pending = state.pendingReflection {
            SessionReflectionSheet(state: state, pending: pending)
                // A fresh identity per session, so the answers and note from
                // the last one don't carry over into the next.
                .id(pending.entryId)
                .background(Theme.background.ignoresSafeArea())
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Above everything, including the reflection prompt: on a first run
    /// there is nothing behind it worth reaching.
    @ViewBuilder private var onboarding: some View {
        if state.isOnboarding {
            OnboardingView(state: state)
                .background(Theme.background.ignoresSafeArea())
                .transition(.opacity)
        }
    }

    @ViewBuilder private func panel(_ panel: ActivePanel?) -> some View {
        switch panel {
        case .newSession:
            full(NewSessionSheet(state: state))
        case .habitEntry:
            full(HabitEntrySheet(state: state))
        case .sleepEntry:
            full(SleepEntrySheet(state: state))
        case .activeSession:
            full(ActiveSessionScreen(state: state))
        #if os(macOS)
        case .morning:
            full(MorningSheet(state: state))
        case .wrapUp:
            full(WrapUpSheet(state: state))
        #endif
        case .none:
            EmptyView()
        }
    }

    /// A panel arriving from the bottom. Its background runs past the safe
    /// area, so nothing of the page shows round its edges.
    private func full(_ panel: some View) -> some View {
        panel
            .background(Theme.background.ignoresSafeArea())
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private static func panelKey(_ panel: ActivePanel?) -> Int {
        switch panel {
        case .none: 0
        case .newSession: 1
        case .habitEntry: 2
        case .sleepEntry: 3
        case .activeSession: 5
        #if os(macOS)
        case .morning: 7
        case .wrapUp: 8
        #endif
        }
    }

    // MARK: - The phone's cover

    #if os(iOS)
    /// Whatever is uppermost in the cover.
    private enum CoverTop {
        case panel(ActivePanel)
        case reflection(PendingReflection)
        case onboarding

        var key: String {
            switch self {
            case .panel(let panel): "panel-\(AppChrome.panelKey(panel))"
            case .reflection(let pending): "reflection-\(pending.entryId)"
            case .onboarding: "onboarding"
            }
        }
    }

    private var top: CoverTop? {
        if state.isOnboarding { return .onboarding }
        if let pending = state.pendingReflection { return .reflection(pending) }
        return state.activePanel.map(CoverTop.panel)
    }

    /// The whole stack while something is up; on the way down, only what was
    /// last on top of it.
    @ViewBuilder private var cover: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if top != nil {
                panel(state.activePanel)
                reflection
                onboarding
            } else {
                switch lastTop {
                case .panel(let last):
                    panel(last)
                case .reflection(let pending):
                    SessionReflectionSheet(state: state, pending: pending)
                        .id(pending.entryId)
                case .onboarding, .none:
                    EmptyView()
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.pendingReflection?.entryId)
        .animation(.easeInOut(duration: 0.25), value: state.isOnboarding)
        .animation(.easeInOut(duration: 0.2), value: Self.panelKey(state.activePanel))
    }
    #endif
}

/// The app's comings and goings: set up on first appearing, and caught up
/// with whatever happened elsewhere on coming back to the front.
private struct Lifecycle: ViewModifier {
    let state: AppState

    func body(content: Content) -> some View {
        content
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
}
