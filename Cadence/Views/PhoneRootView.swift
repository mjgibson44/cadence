#if os(iOS)
import SwiftUI

/// The phone's shell: each of the tabs — Home and the Day — its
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

    /// Room between a page's last row, scrolled all the way down, and the
    /// foot, so it sits clear of the fade rather than in it.
    static let footClearance: CGFloat = 24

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
        // scroll up clear of it — and of the fade above it. Each page takes
        // the room itself: from the 27 releases a navigation stack no longer
        // hands padding put round it on to its pages.
        .environment(\.phoneFootInset, isKeyboardUp ? 0 : footHeight + Self.footClearance)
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

/// The phone's foot: a solid bar across the screen's foot, as the Mac's is —
/// the running session in its own row, a rule, then the tabs at the left and
/// + at the right — with anything needing an answer floating above it.
private struct PhoneFoot: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 8) {
            // The plan's prompt and the rest of what needs an answer, while
            // the app is open; put away, they arrive as notifications.
            DayPromptBanners(state: state)
                .frame(maxWidth: 460)
                .padding(.horizontal, 20)
            VStack(spacing: 0) {
                if state.activeSession != nil {
                    SessionRow(state: state, drawsGlass: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    rule
                } else if state.showsElsewhereRow() {
                    ElsewhereRow(state: state, drawsGlass: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    rule
                }
                HStack(spacing: 10) {
                    AppTabBar(state: state, phoneSized: true, drawsGlass: false)
                    Spacer(minLength: 0)
                    PhoneAddButton(state: state)
                }
                // On the session row's insets, so the Home pill starts where
                // the session's ring does and + ends where its X does.
                .padding(.leading, SessionRow.leadingInset)
                .padding(.trailing, SessionRow.trailingInset)
                .padding(.top, 8)
                .padding(.bottom, 2)
            }
            .frame(maxWidth: .infinity)
            .background(ActiveSessionBar.barColor.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { rule }
        }
    }

    private var rule: some View {
        Rectangle().fill(Theme.divider).frame(height: 1)
    }
}

/// +: a circle the capsule's height, apart from the tabs, opening the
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
                .background(Circle().fill(Theme.control))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state.isAddMenuOpen ? "Close" : "Add")
    }
}

extension EnvironmentValues {
    /// The room the phone's foot takes at the bottom of a page, which its
    /// last rows scroll up clear of.
    @Entry var phoneFootInset: CGFloat = 0
}

/// A page's last rows clear of the phone's foot.
private struct FootClearance: ViewModifier {
    @Environment(\.phoneFootInset) private var inset

    func body(content: Content) -> some View {
        content.safeAreaPadding(.bottom, inset)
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
                .modifier(FootClearance())
                .phoneDestinations(state)
        }
    }
}

/// A page as the phone shows it: its title at the head of the page, where it
/// scrolls away with the rest, and the bar keeping only its buttons — Search
/// and Settings on the right, and the way back on the pages pushed over a
/// tab. The Day is the one exception: its grid fills the page and stays put,
/// so its date stays in the bar.
private struct PhonePage: View {
    let state: AppState
    let page: AppMode

    var body: some View {
        switch page {
        case .day:
            DayView(state: state, showsStrip: false)
                .background(Theme.background.ignoresSafeArea())
                .modifier(DayBar(state: state))
        default:
            ModePage(state: state, mode: page)
                .background(Theme.background.ignoresSafeArea())
                .modifier(ScrollAwayTitle(title: page.label, drawsInBar: page.isTab))
                // Settings first: the bar lays the trailing items out
                // last-applied first, and Edit goes before it.
                .phoneUtilityButtons(state)
                .toolbar {
                    if page == .habit {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Edit") { state.openUtility(.habits) }
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                }
        }
    }
}

/// A page's title at the head of its content, scrolling away with it, and
/// the system's bar with nothing of its own showing but its buttons. A soft
/// blur fades in behind the clock and battery once the page has scrolled up
/// under them, so they stay readable over it.
private struct ScrollAwayTitle: ViewModifier {
    let title: String
    /// A tab's first page draws its title up into the bar's row, beside the
    /// buttons; a page pushed over one has the way back there, so its title
    /// sits under the bar.
    let drawsInBar: Bool
    /// The navigation bar's height, for the title drawn up into its row.
    @State private var barHeight: CGFloat = 44
    /// How far the material behind the status bar has faded in: none at
    /// rest, all of it once the title has scrolled up under the clock. Held
    /// apart from the page and read only by the material, so a scroll
    /// changing it draws that strip again rather than the whole page.
    @State private var statusBarFade = StatusBarFade()

    func body(content: Content) -> some View {
        let statusBar = ScrollingTitle.statusBarHeight
        content
            .environment(\.pageHeader, AnyView(
                ScrollingTitle(title: title, barHeight: barHeight, drawsInBar: drawsInBar)
                    .onGeometryChange(for: Double.self, of: {
                        ScrollingTitle.fade(titleTop: $0.frame(in: .global).minY, statusBar: statusBar)
                    }) { statusBarFade.amount = $0 }
            ))
            .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) {
                barHeight = ScrollingTitle.barHeight(topInset: $0)
            }
            .overlay(alignment: .top) {
                StatusBarMaterial(fade: statusBarFade, height: statusBar)
            }
            .modifier(BareBar(title: title))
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

/// A page's title at the head of its content, so it scrolls off with the
/// page while the bar's buttons stay: on a tab's first page in the row the
/// buttons sit in — drawn up into it, since the page starts under the bar —
/// and on a page pushed over one, just under it.
private struct ScrollingTitle: View {
    let title: String
    /// The bar's height — which differs between releases, so it's measured
    /// rather than assumed.
    let barHeight: CGFloat
    /// Up in the bar's row, beside its buttons, or under the bar, below the
    /// way back.
    var drawsInBar = true

    var body: some View {
        Text(title)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: drawsInBar ? barHeight : 44)
            .padding(.horizontal, 20)
            .padding(.top, drawsInBar ? -barHeight : 0)
    }

    /// The status bar's material, faded in over the title's first twelve
    /// points under the clock — and still either side of them.
    static func fade(titleTop: CGFloat, statusBar: CGFloat) -> Double {
        min(1, max(0, (statusBar - titleTop) / 12))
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

/// How far the material behind the status bar has faded in, kept by
/// reference so only the view that reads it is drawn again when it changes.
@Observable
private final class StatusBarFade {
    var amount: Double = 0
}

/// A soft blur behind the clock and battery, as Music and the system's other
/// apps have it: the page frosted under the status bar and clearing again
/// just below it, with no edge. Faded in as the page scrolls up under them.
private struct StatusBarMaterial: View {
    let fade: StatusBarFade
    let height: CGFloat

    /// How far past the status bar the blur trails off.
    static let tail: CGFloat = 28

    var body: some View {
        let total = height + Self.tail
        ZStack {
            Rectangle().fill(.regularMaterial)
            // Tinted towards the page's own colour, so the blur reads as the
            // page frosted rather than a grey band laid over it.
            Theme.background.opacity(0.7)
        }
        .mask {
            LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: height * 0.7 / total),
                .init(color: .black.opacity(0.7), location: height / total),
                .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .frame(height: total)
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(edges: .top)
        .opacity(fade.amount)
        .allowsHitTesting(false)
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

/// The Day page's bar: the day it's showing on the left, and on the right
/// arrows a day back and forward, then the calendar beside Settings. The
/// arrows, or the Day tab, are the way back to today.
private struct DayBar: ViewModifier {
    @Bindable var state: AppState

    func body(content: Content) -> some View {
        content
            .modifier(LeadingTitle(title: DayStrip.title(state.selectedDay)))
            // Search and Settings first: the bar lays the trailing items
            // out last-applied first, and the calendar goes before them.
            .phoneUtilityButtons(state)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        state.stepDay(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .accessibilityLabel("Previous day")
                    Button {
                        state.stepDay(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .foregroundStyle(state.isSelectedDayToday ? Theme.textTertiary : Theme.textPrimary)
                    }
                    .disabled(state.isSelectedDayToday)
                    .accessibilityLabel("Next day")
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
    /// Settings in the corner of a page's bar. Search lives on the Notes
    /// page, under its title — the one place it's worth having.
    func phoneUtilityButtons(_ state: AppState) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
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
            Group {
                switch route {
                case .page(let mode):
                    PhonePage(state: state, page: mode)
                case .utility(.settings):
                    SettingsSheet(state: state, showsHeader: false)
                        .background(Theme.background.ignoresSafeArea())
                        .modifier(ScrollAwayTitle(title: UtilityPage.settings.title, drawsInBar: false))
                case .utility(.habits):
                    HabitEditorPage(state: state)
                        .background(Theme.background.ignoresSafeArea())
                        .modifier(ScrollAwayTitle(title: UtilityPage.habits.title, drawsInBar: false))
                case .utility(.search):
                    PhoneSearchPage(state: state)
                }
            }
            .modifier(FootClearance())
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
            .modifier(ScrollAwayTitle(title: UtilityPage.search.title, drawsInBar: false))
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
            PageHeader()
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
