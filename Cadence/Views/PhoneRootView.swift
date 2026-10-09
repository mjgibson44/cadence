#if os(iOS)
import SwiftUI

/// The phone's shell: Summary, with the pages its cards open — Today among
/// them — pushed over it with a back button; + on its own at the bottom
/// right; and while a session runs, the session riding just above it.
/// Search and Settings are a pair in the corner of every page.
///
/// The Mac keeps its own shell, `RootView`; both wear `AppChrome`, so the
/// panels, the reflection prompt and the first run behave the same on each.
struct PhoneRootView: View {
    @Bindable var state: AppState
    /// What was picked from the + menu, done once the menu has gone.
    @State private var chosenAdd: AddMenuItem?

    var body: some View {
        HomeView(state: state)
            .tint(Theme.accent)
            // A cover rather than an overlay: the system's controllers take
            // touches through anything SwiftUI draws over them. Raised and
            // lowered without its slide, so the menu can make its own entrance.
            .fullScreenCover(isPresented: $state.isAddMenuOpen, onDismiss: {
                chosenAdd?.action()
                chosenAdd = nil
            }) {
                AddMenuCover(state: state) { item in
                    chosenAdd = item
                    AddMenuCover.setOpen(false, state)
                }
                .presentationBackground(.clear)
                .preferredColorScheme(.dark)
            }
            .modifier(AppChrome(state: state))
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
    func phoneUtilityButtons(_ state: AppState) -> some View {
        toolbar {
            // One group, so the 26 releases draw the two as a single small
            // bar rather than two separate circles.
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    state.openUtility(.search)
                } label: {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.textPrimary)
                }
                .accessibilityLabel("Search")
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
            case .page(.day):
                // Its header is its own row — back, the days, the calendar,
                // Search and Settings — which the system bar has no room
                // for between its buttons.
                DayView(state: state)
                    .background(Theme.background.ignoresSafeArea())
                    .toolbar(.hidden, for: .navigationBar)
                    .phoneBottomBar(state)
            case .page(let mode):
                ModePage(state: state, mode: mode)
                    .background(Theme.background.ignoresSafeArea())
                    .phoneTitle(mode.label)
                    .phoneBottomBar(state)
                    .phoneUtilityButtons(state)
            case .utility(.settings):
                SettingsSheet(state: state, showsHeader: false)
                    .phoneTitle(UtilityPage.settings.title)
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

// MARK: - The bottom bar

extension View {
    /// + at the foot of a page, and the session above it — or, on a wide
    /// screen, beside it. Every page the stack can show wears it.
    func phoneBottomBar(_ state: AppState) -> some View {
        modifier(PhoneBottomBar(state: state))
    }
}

private struct PhoneBottomBar: ViewModifier {
    @Bindable var state: AppState
    /// The page's width: wide enough — on its side, or on an iPad — and the
    /// session sits in the bar beside + rather than above it.
    @State private var width: CGFloat = 0

    private var isWide: Bool { width >= 700 }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            // Inside the page's own navigation stack, where it takes its
            // taps: drawn from outside the stack, the stack beneath took them.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !isWide, state.activeSession != nil {
                    SessionRow(state: state)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
            }
            .toolbar {
                gap
                if isWide, state.activeSession != nil {
                    ToolbarItem(placement: .bottomBar) {
                        SessionRow(state: state, drawsGlass: false)
                            .frame(width: 460)
                    }
                    gap
                }
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        AddMenuCover.setOpen(true, state)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    // Press and slide, as in Messages: the menu opens under
                    // the finger, and letting go on a row picks it.
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 10, coordinateSpace: .global)
                            .onChanged { value in
                                AddMenuCover.setOpen(true, state)
                                state.addMenuDrag = AddMenuDrag(point: value.location, ended: false)
                            }
                            .onEnded { value in
                                state.addMenuDrag = AddMenuDrag(point: value.location, ended: true)
                            }
                    )
                    .accessibilityLabel("Add")
                }
            }
    }

    /// What sets one group of the bar apart from the next: on the 26
    /// releases, a gap that splits the glass; before them, room that pushes
    /// the items apart.
    @ToolbarContentBuilder private var gap: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarSpacer(.flexible, placement: .bottomBar)
        } else {
            ToolbarItem(placement: .bottomBar) { Spacer() }
        }
    }
}

// MARK: - The + menu

/// Where a finger that went down on + has got to, in the window's space.
struct AddMenuDrag: Equatable {
    var point: CGPoint
    /// Lifted: pick whatever is under it.
    var ended: Bool
}

/// The phone's + menu as Messages has it: the page blurs away behind it, and
/// the pane grows out of the corner the + sits in. A finger pressed anywhere
/// on the pane lights the row beneath it and follows as it slides, letting go
/// on a row picks it, and a tap off the pane puts it away. A finger that went
/// down on + itself can slide straight up onto it.
struct AddMenuCover: View {
    @Bindable var state: AppState
    /// Called once the pane has gone, with what was picked, if anything.
    let onClose: (AddMenuItem?) -> Void

    @State private var shown = false
    @State private var isClosing = false
    @State private var highlighted: String?
    /// The pane in the window's space, to place a finger from + on it.
    @State private var paneFrame: CGRect = .zero

    /// Opens or closes the cover with no slide of its own.
    static func setOpen(_ open: Bool, _ state: AppState) {
        guard state.isAddMenuOpen != open else { return }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { state.isAddMenuOpen = open }
    }

    var body: some View {
        let items = AddMenuItem.all(state)
        ZStack(alignment: .bottomTrailing) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .opacity(shown ? 1 : 0)
                .contentShape(Rectangle())
                .onTapGesture { close(nil) }
                .accessibilityHidden(true)

            AddMenuList(items: items, highlighted: highlighted) { close($0) }
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { paneFrame = $0 }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { track($0.location, in: items, ended: false) }
                        .onEnded { track($0.location, in: items, ended: true) }
                )
                .scaleEffect(shown ? 1 : 0.15, anchor: .bottomTrailing)
                .opacity(shown ? 1 : 0)
                .padding(.trailing, 12)
                .padding(.bottom, 4)
        }
        .sensoryFeedback(.selection, trigger: highlighted) { _, new in new != nil }
        .accessibilityAction(.escape) { close(nil) }
        .onAppear {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { shown = true }
        }
        .onChange(of: state.addMenuDrag) { _, drag in
            guard let drag else { return }
            if drag.ended { state.addMenuDrag = nil }
            guard paneFrame != .zero else { return }
            let local = CGPoint(x: drag.point.x - paneFrame.minX, y: drag.point.y - paneFrame.minY)
            track(local, in: items, ended: drag.ended)
        }
    }

    /// A finger at `point`, in the pane's own space: lights the row under it,
    /// and picks it if this is where the finger lifted.
    private func track(_ point: CGPoint, in items: [AddMenuItem], ended: Bool) {
        guard !isClosing else { return }
        let item = AddMenuList.item(at: point, in: items)
        if ended {
            highlighted = nil
            if let item { close(item) }
        } else if highlighted != item?.id {
            highlighted = item?.id
        }
    }

    private func close(_ item: AddMenuItem?) {
        guard !isClosing else { return }
        isClosing = true
        withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
            shown = false
            highlighted = nil
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(230))
            onClose(item)
        }
    }
}

#endif
