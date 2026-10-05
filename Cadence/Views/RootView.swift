import SwiftUI

#if os(macOS)
/// The Mac's window, the phone's pages in it: Home and the Day as tabs along
/// the top with search, add and settings beside them, the page, and the
/// session bar under it. A page Home's cards open carries a row with the way
/// back. The phone has its own shell — `PhoneRootView`.
struct RootView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header

            // One header rule for every mode, so the pages stay consistent.
            Rectangle().fill(Theme.divider).frame(height: 1)

            if state.mode != state.mode.tab {
                PageBackBar(title: state.mode.label) { state.mode = state.mode.tab }
            }
            ModePage(state: state, mode: state.mode)

            // The bar rides under every page, running or not: the session
            // when there is one, and what to start when there isn't.
            ActiveSessionBar(state: state)
        }
        .background(Theme.background)
        // Belt and braces: a child that insists on being too wide should be
        // clipped, not allowed to drag the whole layout off both edges.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        // A resizable window needs a floor.
        .frame(minWidth: Constants.UI.minWindowWidth, minHeight: Constants.UI.minWindowHeight)
        .modifier(AppChrome(state: state))
    }

    /// The tab row: Home and the Day, then everything that isn't about the
    /// page below — the search over every day at once, the add menu, and
    /// settings. Home stays lit on the pages its cards open.
    ///
    /// Its labels start on the same gutter as the content under them — the
    /// tabs carry a chip the rest of the header doesn't, so their boxes are
    /// pulled back out to put the text, not the chip, on the gutter.
    private var header: some View {
        HStack(spacing: ModeTab.gap) {
            ForEach(AppMode.tabs) { mode in
                ModeTab(label: mode.label, isSelected: state.mode.tab == mode) {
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

/// The row over a page Home opened, as the phone's navigation bar has it: the
/// way back to Home on the left, the page's name in the middle. ⌘[ goes back
/// too, as it does in any Mac app that pages.
private struct PageBackBar: View {
    let title: String
    let onBack: () -> Void
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                HStack {
                    Button(action: onBack) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 15, weight: .semibold))
                            Text("Home")
                                .font(.system(size: 16))
                        }
                        .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textSecondary)
                        .padding(.horizontal, 8)
                        .frame(height: DateNavBar.buttonBox)
                        .background(isHovered ? Theme.chip : .clear)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                        .frame(height: DateNavBar.buttonHit)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { isHovered = $0 }
                    .keyboardShortcut("[", modifiers: .command)
                    .help("Back to Home")
                    Spacer()
                }
                // The chevron, not its hover box, sits on the gutter.
                .padding(.leading, 20 - 8)
            }
            .frame(height: DateNavBar.height)
            Rectangle().fill(Theme.divider).frame(height: 1)
        }
        .background(Theme.background)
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
        case .settings:
            full(SettingsSheet(state: state))
        case .activeSession:
            full(ActiveSessionScreen(state: state))
        case .search:
            full(SearchSheet(state: state))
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
        case .settings: 4
        case .activeSession: 5
        case .search: 6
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
