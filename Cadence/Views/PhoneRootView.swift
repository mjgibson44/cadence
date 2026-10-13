#if os(iOS)
import SwiftUI

/// The phone's shell: each of the tabs — Home, the Day and the habits — its
/// own navigation stack, under the system's navigation bars; and along the
/// foot, one row of our own: the tabs in a glass capsule as Apple's bar draws
/// them, and + in its own circle beside it — which Apple's bar won't do from
/// the 27 releases, where it pulls that circle into the capsule. A running
/// session rides just above the row.
///
/// The Mac keeps its own shell, `RootView`; both wear `AppChrome`, so the
/// panels, the reflection prompt and the first run behave the same on each.
struct PhoneRootView: View {
    @Bindable var state: AppState
    /// The foot's height, so the + menu can rise from just above it.
    @State private var footHeight: CGFloat = 0
    /// The keyboard covers the foot anyway; while it's up the foot steps
    /// aside rather than riding up on top of it.
    @State private var isKeyboardUp = false

    var body: some View {
        let tabs = AppMode.tabs(state.preferences)
        // A tab whose part was switched off is Home again.
        let shown = tabs.contains(state.tab) ? state.tab : .home
        // Every tab kept alive, the one showing on top, so each comes back
        // where it was left.
        ZStack {
            ForEach(tabs) { page in
                let isShown = page == shown
                PhoneTabStack(state: state, page: page)
                    .opacity(isShown ? 1 : 0)
                    .allowsHitTesting(isShown)
                    .accessibilityHidden(!isShown)
            }
        }
        // The pages run on under the foot, but their last rows can still
        // scroll up clear of it.
        .safeAreaPadding(.bottom, isKeyboardUp ? 0 : footHeight)
        .overlay(alignment: .bottom) {
            if !isKeyboardUp {
                // The page fading into its own colour under the foot.
                LinearGradient(colors: [Theme.background.opacity(0), Theme.background.opacity(0.9)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: footHeight + 32)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if !isKeyboardUp {
                PhoneFoot(state: state)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { footHeight = $0 }
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .overlay { AddMenuPopup(state: state, bottomInset: isKeyboardUp ? 0 : footHeight) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardUp = false
        }
        .tint(Theme.accent)
        .modifier(AppChrome(state: state))
    }
}

/// The phone's foot: the tabs' capsule filling the row and + beside it,
/// with the running session above them.
private struct PhoneFoot: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 8) {
            if state.activeSession != nil {
                SessionRow(state: state)
                    .frame(maxWidth: 460)
            }
            HStack(spacing: 10) {
                AppTabBar(state: state, fillsRow: true)
                PhoneAddButton(state: state)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 2)
    }
}

/// +: a glass circle the capsule's height, apart from the tabs, opening the
/// menu of everything there is to add — and, turned a quarter of the way
/// round to ×, shutting it again.
private struct PhoneAddButton: View {
    @Bindable var state: AppState

    var body: some View {
        Button {
            state.isAddMenuOpen.toggle()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .rotationEffect(.degrees(state.isAddMenuOpen ? 45 : 0))
                .animation(.spring(duration: 0.32, bounce: 0.2), value: state.isAddMenuOpen)
                .frame(width: AppTabBar.rowHeight, height: AppTabBar.rowHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassPill(in: Circle())
        .accessibilityLabel(state.isAddMenuOpen ? "Close" : "Add")
    }
}

/// One tab: its page at the foot of its own navigation stack.
private struct PhoneTabStack: View {
    @Bindable var state: AppState
    let page: AppMode

    var body: some View {
        NavigationStack(path: Binding(
            get: { state.tabPaths[page] ?? [] },
            set: { state.tabPaths[page] = $0 }
        )) {
            PhonePage(state: state, page: page)
                .phoneDestinations(state)
        }
    }
}

/// A page as the phone shows it, in the system's navigation bar: the tabs'
/// first pages with their title on the left, at the size the Day's is, and
/// Search and Settings on the right; the pages pushed over Home with the
/// system's title and its way back.
private struct PhonePage: View {
    let state: AppState
    let page: AppMode
    /// The navigation bar's height, for the title drawn up into its row.
    @State private var barHeight: CGFloat = 44
    /// Where the scrolling title's top is on screen — at rest, just under
    /// the status bar; above it once the page has scrolled.
    @State private var titleTop: CGFloat?

    var body: some View {
        Group {
            switch page {
            case .day:
                DayView(state: state, showsStrip: false)
                    .background(Theme.background.ignoresSafeArea())
                    .modifier(DayBar(state: state))
            case .home, .habit:
                // The title scrolls off with the page; the bar keeps only
                // its buttons, with nothing drawn behind them.
                ModePage(state: state, mode: page, header: AnyView(
                    ScrollingTitle(title: page.label, barHeight: barHeight)
                        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }) {
                            titleTop = $0
                        }
                ))
                    .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) {
                        barHeight = ScrollingTitle.barHeight(topInset: $0)
                    }
                    .overlay(alignment: .top) {
                        // The system's bar material behind the clock and
                        // battery, as its own bars have it, once the page
                        // has scrolled up under them.
                        let statusBar = ScrollingTitle.statusBarHeight
                        Rectangle()
                            .fill(.bar)
                            .frame(height: statusBar)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .ignoresSafeArea(edges: .top)
                            .opacity(min(1, max(0, statusBar - (titleTop ?? statusBar)) / 12))
                            .allowsHitTesting(false)
                    }
                    .background(Theme.background.ignoresSafeArea())
                    .modifier(BareBar(title: page.label))
                    .toolbar {
                        if page == .habit {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Edit") { state.openUtility(.habits) }
                                    .foregroundStyle(Theme.textPrimary)
                            }
                        }
                    }
                    .phoneUtilityButtons(state)
            default:
                ModePage(state: state, mode: page)
                    .background(Theme.background.ignoresSafeArea())
                    .phoneTitle(page.label)
                    // Notes has its search bar right under the title.
                    .phoneUtilityButtons(state, showsSearch: page != .notes)
            }
        }
    }
}

/// A tab's first page titled on the left of the system's bar, as the Day
/// page's date is, rather than in the system's large title. It's still the
/// page's navigation title — the pages pushed over it name it on their way
/// back — but the bar doesn't draw that one.
private struct LeadingTitle: ViewModifier {
    let title: String

    func body(content: Content) -> some View {
        // Its own width: left to the bar, an item is cut down to "H…".
        let label = Text(title)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .fixedSize()
        if #available(iOS 26, *) {
            content
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
                        .sharedBackgroundVisibility(.hidden)
                    ToolbarItem(placement: .topBarLeading) { label }
                        .sharedBackgroundVisibility(.hidden)
                }
        } else {
            content
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
                    ToolbarItem(placement: .topBarLeading) { label }
                }
        }
    }
}

/// A page's title at the head of its content, in the row the bar's buttons
/// sit in — drawn up into it, since the page starts under the bar — so it
/// scrolls off with the page while the buttons stay.
private struct ScrollingTitle: View {
    let title: String
    /// The bar's height — which differs between releases, so it's measured
    /// rather than assumed.
    let barHeight: CGFloat

    var body: some View {
        Text(title)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: barHeight)
            .padding(.horizontal, 20)
            .padding(.top, -barHeight)
    }

    /// How tall the navigation bar over a page is: the page's top inset,
    /// less the status bar's.
    static func barHeight(topInset: CGFloat) -> CGFloat {
        max(0, topInset - statusBarHeight)
    }

    static var statusBarHeight: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.statusBarManager?.statusBarFrame.height }
            .max() ?? 0
    }
}

/// The system's bar with nothing of its own showing — no title, no
/// background, no blur — only the buttons put in it. The title is still the
/// page's, for the way back from the pages pushed over it.
private struct BareBar: ViewModifier {
    let title: String

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
                        .sharedBackgroundVisibility(.hidden)
                }
                .toolbarBackground(.hidden, for: .navigationBar)
                .scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
                }
                .toolbarBackground(.hidden, for: .navigationBar)
        }
    }
}

/// The Day page's bar: the day it's showing on the left — and, away from
/// today, the way back to it — and the calendar beside Search and Settings
/// on the right.
private struct DayBar: ViewModifier {
    @Bindable var state: AppState

    func body(content: Content) -> some View {
        content
            .modifier(LeadingTitle(title: DayStrip.title(state.selectedDay)))
            // Search and Settings first: the bar lays the trailing items
            // out last-applied first, and the calendar goes before them.
            .phoneUtilityButtons(state)
            .toolbar {
                if !state.isSelectedDayToday {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Today") { state.selectDay(Date()) }
                            .foregroundStyle(Theme.accent)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    DayCalendarButton(state: state)
                }
            }
    }
}

// MARK: - Navigation

/// Swipe back from the left edge on a page that hides the system's bar — the
/// Today page, which draws its own — as on any other. Hiding the bar turns
/// the gesture off with it.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

extension View {
    /// A page's title in its bar, on the leading edge as the 26 releases' own
    /// apps have it, rather than centred between the bar's buttons.
    func phoneTitle(_ title: String) -> some View {
        navigationTitle(title)
            .toolbarTitleDisplayMode(.inlineLarge)
    }

    /// Search and Settings as one small pair in the corner of a page's bar.
    func phoneUtilityButtons(_ state: AppState, showsSearch: Bool = true) -> some View {
        toolbar {
            // One group, so the 26 releases draw the two as a single small
            // bar rather than two separate circles.
            ToolbarItemGroup(placement: .topBarTrailing) {
                if showsSearch {
                    Button {
                        state.openUtility(.search)
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .accessibilityLabel("Search")
                }
                Button {
                    state.openUtility(.settings)
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(Theme.textPrimary)
                }
                .accessibilityLabel("Settings")
            }
        }
    }

    /// Everything the stack can push: the pages Summary's cards open, and
    /// Search and Settings, which push like any other page rather than rising
    /// over it. Put on the stack's first page, once.
    func phoneDestinations(_ state: AppState) -> some View {
        navigationDestination(for: PhoneRoute.self) { route in
            switch route {
            case .page(let mode):
                PhonePage(state: state, page: mode)
            case .utility(.settings):
                SettingsSheet(state: state, showsHeader: false)
                    .phoneTitle(UtilityPage.settings.title)
            case .utility(.habits):
                HabitEditorPage(state: state)
                    .background(Theme.background.ignoresSafeArea())
                    .phoneTitle(UtilityPage.habits.title)
            case .utility(.search):
                PhoneSearchPage(state: state)
            }
        }
    }
}

/// Search, as the system's own apps have it: the field at the foot of the
/// page, sitting just above the keyboard once it's up, with the round X
/// beside it to put it away. Every entry that matches is listed above; a hit
/// opens its day.
private struct PhoneSearchPage: View {
    let state: AppState
    @State private var query = ""
    @State private var isSearching = false

    var body: some View {
        SearchResultsPage(state: state, query: query)
            .background(Theme.background.ignoresSafeArea())
            .phoneTitle(UtilityPage.search.title)
            .searchable(text: $query, isPresented: $isSearching, prompt: "Search entries")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .modifier(SearchFieldAtFoot())
            // Straight to typing, as opening search anywhere else does.
            .task { isSearching = true }
    }
}

/// The hits, inside the search so they can tell when the field is put away:
/// the X with nothing typed means done with searching, and goes back to the
/// page Search was opened from. With something typed it only clears.
private struct SearchResultsPage: View {
    let state: AppState
    let query: String
    @Environment(\.isSearching) private var isSearching
    /// What the field held before the X put it away — which clears it as it
    /// goes, so by the time the field has gone it reads empty either way.
    @State private var lastTyped = ""

    var body: some View {
        ScrollView {
            SearchResultsList(state: state, query: query)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        // The keyboard covers half a phone; the first scroll of the results
        // puts it away.
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: query) { old, new in
            // A field emptied all at once was cleared, not typed back to
            // nothing: remember what it held.
            lastTyped = new.isEmpty && old.count > 1 ? old : new
        }
        .onChange(of: isSearching) { _, searching in
            guard !searching else { return }
            if lastTyped.isEmpty {
                // After the field has finished putting itself away: a pop
                // asked for while it's still going is dropped, the path
                // emptied and the page left standing.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(600))
                    state.closeUtility()
                }
            }
            lastTyped = ""
        }
    }
}

/// On the 26 releases the field goes in the bottom bar, where it rises above
/// the keyboard; before them it stays in the navigation bar.
private struct SearchFieldAtFoot: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.toolbar {
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
        } else {
            content
        }
    }
}

#endif
