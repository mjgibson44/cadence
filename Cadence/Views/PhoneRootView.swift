#if os(iOS)
import SwiftUI

/// The phone's shell, after Apple's Fitness app: the pages, and at the foot
/// of each one a bottom toolbar — Home and the Day as a pair of icons on the
/// left, + on its own on the right, and while a session runs, the session
/// between them, the way Safari puts its address between its buttons. Only
/// as wide as they need to be, like the Search and Settings pair at the top.
///
/// The system tab bar always spans the width of a phone, so it's hidden and
/// the toolbar stands in for it. The toolbar is the system's own, not drawn
/// over the page: anything SwiftUI drew over a page's scroll view lost its
/// taps to the page beneath. The TabView stays underneath so each tab keeps
/// its own place — a pushed page stays pushed.
///
/// The Mac keeps its own shell, `RootView`; both wear `AppChrome`, so the
/// panels, the reflection prompt and the first run behave the same on each.
struct PhoneRootView: View {
    @Bindable var state: AppState
    /// What was picked from the + menu, done once the menu has gone.
    @State private var chosenAdd: AddMenuItem?

    var body: some View {
        TabView(selection: $state.phoneTab) {
            Tab(value: PhoneTab.home) {
                HomeView(state: state)
            }
            Tab(value: PhoneTab.day) {
                NavigationStack(path: $state.dayPath) {
                    DayView(state: state)
                        .background(Theme.background.ignoresSafeArea())
                        // The strip is the Day's header, Search and Settings
                        // and all; there's no title to put over it.
                        .toolbar(.hidden, for: .navigationBar)
                        .phoneBottomBar(state)
                        .phoneDestinations(state)
                }
            }
        }
        .tint(Theme.accent)
        .sheet(isPresented: $state.isAddMenuOpen, onDismiss: {
            chosenAdd?.action()
            chosenAdd = nil
        }) {
            AddMenuSheet(state: state) { item in
                chosenAdd = item
                state.isAddMenuOpen = false
            }
            .presentationDetents([.height(AddMenuSheet.height(state))])
            .presentationDragIndicator(.visible)
            .presentationBackground(Theme.background)
        }
        .modifier(AppChrome(state: state))
    }
}

// MARK: - Navigation

extension View {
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

    /// Everything a tab's stack can push: the pages Summary's cards open,
    /// and Search and Settings, which push like any other page rather than
    /// rising over it. Put on the stack's first page, once.
    func phoneDestinations(_ state: AppState) -> some View {
        navigationDestination(for: PhoneRoute.self) { route in
            switch route {
            case .page(let mode):
                ModePage(state: state, mode: mode)
                    .background(Theme.background.ignoresSafeArea())
                    .navigationTitle(mode.label)
                    .navigationBarTitleDisplayMode(.inline)
                    .phoneBottomBar(state)
                    .phoneUtilityButtons(state)
            case .utility(.settings):
                SettingsSheet(state: state, showsHeader: false)
                    .navigationTitle(UtilityPage.settings.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.hidden, for: .tabBar)
            case .utility(.search):
                PhoneSearchPage(state: state)
            }
        }
    }
}

/// Search, as the system's own apps have it: the field at the foot of the
/// page, sitting just above the keyboard once it's up, with the round X
/// beside it to put it away. Every entry that matches is listed above; a hit
/// opens its day on the Today tab.
private struct PhoneSearchPage: View {
    let state: AppState
    @State private var query = ""
    @State private var isSearching = false

    var body: some View {
        ScrollView {
            SearchResultsList(state: state, query: query)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
        }
        // The keyboard covers half a phone; the first scroll of the results
        // puts it away.
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(UtilityPage.search.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .searchable(text: $query, isPresented: $isSearching, prompt: "Search entries")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .modifier(SearchFieldAtFoot())
        // Straight to typing, as opening search anywhere else does.
        .task { isSearching = true }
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
    /// The tabs, the session and + along the foot of a page in a navigation
    /// stack, and the system's own tab bar out of the way. Every page a tab
    /// can show wears it — a pushed page as much as the tab's first.
    func phoneBottomBar(_ state: AppState) -> some View {
        modifier(PhoneBottomBar(state: state))
    }
}

private struct PhoneBottomBar: ViewModifier {
    @Bindable var state: AppState
    /// The page's width: wide enough — on its side, or on an iPad — and the
    /// session sits between the buttons rather than above them.
    @State private var width: CGFloat = 0

    private var isWide: Bool { width >= 700 }

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .tabBar)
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
                ToolbarItemGroup(placement: .bottomBar) {
                    ForEach(PhoneTab.order, id: \.self) { tab($0) }
                }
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
                        state.isAddMenuOpen = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                    }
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

    /// One tab: its icon over its name, as a tab bar has them, in the accent
    /// while it's the page showing.
    private func tab(_ tab: PhoneTab) -> some View {
        let isSelected = state.phoneTab == tab
        return Button {
            state.phoneTab = tab
        } label: {
            VStack(spacing: 2) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 16, weight: .semibold))
                Text(tab.label)
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(isSelected ? Theme.accent : Theme.textSecondary)
            .frame(minWidth: 56)
        }
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#endif
