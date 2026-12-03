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
/// and `NowPanel` takes the rest. Wider still, a month to jump around in and
/// the habits' streaks join on the left.
private struct MacZoomLayout: View {
    @Bindable var state: AppState
    let width: CGFloat

    static let twoColumns: CGFloat = 760
    static let threeColumns: CGFloat = 1280
    static let navigatorWidth: CGFloat = 300

    var body: some View {
        let showsNow = width >= Self.twoColumns
        let showsNavigator = width >= Self.threeColumns
        HStack(spacing: 0) {
            if showsNavigator {
                MonthNavigator(state: state)
                    .frame(width: Self.navigatorWidth)
                rule
            }
            ZoomColumn(state: state, showsSession: !showsNow)
                .frame(width: showsNow ? columnWidth(showsNavigator: showsNavigator) : nil)
                .frame(maxWidth: showsNow ? nil : .infinity)
            if showsNow {
                rule
                NowPanel(state: state)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showsNow)
        .animation(.easeInOut(duration: 0.2), value: showsNavigator)
    }

    /// The page's column: about half of what the navigator leaves, held
    /// a little over a phone's width — enough for the day's finer grid.
    private func columnWidth(showsNavigator: Bool) -> CGFloat {
        let rest = width - (showsNavigator ? Self.navigatorWidth + 1 : 0)
        return min(620, max(540, rest * 0.5))
    }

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

    var body: some View {
        ZoomPage(state: state)
            .safeAreaInset(edge: .bottom, spacing: 0) {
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
                        AddMenuButton(state: state)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
    }
}

/// The wide window's left column: a month to jump to any day in, stepped a
/// month at a time, and each habit's streak under it.
private struct MonthNavigator: View {
    @Bindable var state: AppState
    @State private var month: Date = Date()

    var body: some View {
        let now = Date()
        let row = CalendarPeriods.monthRow(month, now: now)
        let thisMonth = MonthRows.start(ofMonthContaining: now)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 4) {
                        Text(month.formatted(.dateTime.month(.wide).year()))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: 0)
                        GlassIconButton(symbol: "chevron.left", label: "Previous month") {
                            month = Calendar.current.date(byAdding: .month, value: -1, to: month) ?? month
                        }
                        GlassIconButton(symbol: "chevron.right", label: "Next month") {
                            month = Calendar.current.date(byAdding: .month, value: 1, to: month) ?? month
                        }
                        .disabled(row.start >= thisMonth)
                        .opacity(row.start >= thisMonth ? 0.35 : 1)
                    }
                    MonthCalendar(state: state, month: row, statsByDay: SummaryView.statsByDay(state), now: now)
                }
                streaks(now: now)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
        }
        .scrollIndicators(.hidden)
        .onAppear { month = state.selectedDay }
        .onChange(of: state.selectedDay) { _, day in month = day }
    }

    @ViewBuilder
    private func streaks(now: Date) -> some View {
        let habits = state.preferences.habitsEnabled
            ? WidgetBridge.snapshot(statsStore: state.statsStore, habitStore: state.habitStore,
                                    sleepStore: state.sleepStore, sessionTypeStore: state.sessionTypeStore,
                                    active: state.activeSession, suggestion: nil, now: now).habits
            : []
        if !habits.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Streaks")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                ForEach(habits) { habit in
                    HStack(spacing: 10) {
                        TypeIcon(symbol: habit.icon, size: 13)
                            .foregroundStyle(habit.color)
                            .frame(width: 18)
                        Text(habit.name)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(habit.streak == 1 ? "1 day" : "\(habit.streak) days")
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(habit.streak > 0 ? Theme.textPrimary : Theme.textTertiary)
                    }
                }
            }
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
