import SwiftUI

#if os(macOS)
/// The Mac's window: Home and the Day a tab apiece in the bar
/// along the window's foot, with the running session in its middle and + at
/// its right; the other pages Home's cards open with the way back in their
/// bar; Search and Settings in the bar's corner on every page; and floating
/// over the foot whatever needs answering. Narrower than `narrowWidth`, the
/// foot is the phone's instead. ⌘F and ⌘, open Search and Settings from
/// anywhere. The phone has its own shell — `PhoneRootView`.
struct RootView: View {
    @Bindable var state: AppState

    /// Below this the window's foot is the phone's: the session over the
    /// tabs, + beside them.
    static let narrowWidth: CGFloat = 640

    @State private var windowWidth: CGFloat = .greatestFiniteMagnitude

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
                    case .habits: HabitEditorPage(state: state)
                    }
                }
                .background(Theme.background)
            } else {
                // One page that zooms between a day, its week and its month,
                // as on the phone — with what's happening now beside it once
                // the window has room, and a month to jump around in once it
                // has more.
                MacZoomLayout(state: state, width: windowWidth)
            }
        }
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
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { windowWidth = $0 }
        .modifier(AppChrome(state: state))
    }
}

/// The Mac's window around the single page. Narrow, it's the phone: the
/// page alone, Today and + floating at its foot with the running session
/// above them. Wider, the page keeps about a phone's width — a little more —
/// and `NowPanel` takes the rest.
private struct MacZoomLayout: View {
    @Bindable var state: AppState
    let width: CGFloat

    /// The day's column and a Now panel wide enough to read.
    static let twoColumns: CGFloat = 560 + 1 + 340

    var body: some View {
        let showsNow = width >= Self.twoColumns
        HStack(spacing: 0) {
            ZoomColumn(state: state, showsSession: !showsNow)
                .frame(width: showsNow ? columnWidth : nil)
                .frame(maxWidth: showsNow ? nil : .infinity)
            if showsNow {
                rule
                ZStack {
                    if state.activePanel == .morning {
                        // The Day Planner opens in this column, the day
                        // still in view beside it.
                        MorningSheet(state: state)
                            .background(Theme.background)
                            .transition(.opacity)
                    } else {
                        NowPanel(state: state)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.2), value: state.activePanel == .morning)
            }
        }
        // No animation as the panel comes or goes: easing the day column's
        // width would sweep its pages sideways on the way.
        .onChange(of: showsNow, initial: true) { _, shows in state.hasSideColumn = shows }
    }

    /// The page's column: one fixed width, a little over a phone's —
    /// enough for the day's finer grid — so resizing the window only ever
    /// changes the Now panel, never the day's layout.
    private var columnWidth: CGFloat { 560 }

    private var rule: some View {
        Rectangle().fill(Theme.divider).frame(width: 1)
    }
}

/// The single page with Today and + floating at its foot, as on the phone —
/// and, when there's no Now panel beside it, the running session and the
/// prompts above them.
private struct ZoomColumn: View {
    @Bindable var state: AppState
    let showsSession: Bool
    /// The foot's height, which the page's last rows scroll up clear of.
    @State private var footHeight: CGFloat = 0

    var body: some View {
        // The page runs on behind the floating foot, as on the phone; its
        // last rows can still scroll up clear of it.
        ZoomPage(state: state)
            .safeAreaPadding(.bottom, footHeight + 12)
            .overlay(alignment: .bottom) {
                VStack(spacing: 10) {
                    if showsSession {
                        DayPromptBanners(state: state)
                        if state.activeSession != nil {
                            SessionRow(state: state)
                        } else if state.showsElsewhereRow() {
                            ElsewhereRow(state: state)
                        }
                    }
                    HStack {
                        TodayButton(state: state)
                        Spacer(minLength: 0)
                        ZoomStepButtons(state: state)
                        AddMenuButton(state: state)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { footHeight = $0 }
            }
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
    /// The Habits page's Edit, which opens the habits' editor.
    var onEdit: (() -> Void)? = nil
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
                if let onEdit {
                    GlassTextButton(label: "Edit", help: "Add, rename or remove habits", action: onEdit)
                }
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
            // The Day Planner sits in the column beside the page when the
            // window has one; anything else covers the window.
            .overlay { panel(state.activePanel == .morning && state.hasSideColumn ? nil : state.activePanel) }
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
        case .morning:
            full(MorningSheet(state: state))
        case .wrapUp:
            full(WrapUpSheet(state: state))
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
        case .morning: 7
        case .wrapUp: 8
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
                // Coming back to the app on a morning not yet started opens on
                // the plan for it.
                state.presentMorningIfDue()
            }
    }
}
