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
                NavigationStack {
                    DayView(state: state)
                        .background(Theme.background.ignoresSafeArea())
                        // The strip is the Day's header; there's no title
                        // to put over it.
                        .toolbar(.hidden, for: .navigationBar)
                        .phoneBottomBar(state)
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

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItemGroup(placement: .bottomBar) {
                    tab(.home, "Home", "square.grid.2x2.fill")
                    tab(.day, "Day", "calendar")
                }
                gap
                if state.activeSession != nil || state.posturePrompt != nil {
                    ToolbarItem(placement: .bottomBar) {
                        SessionToolbarItem(state: state)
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

    /// One tab's icon; the one showing is in the accent, as the system's own
    /// bar marks it.
    private func tab(_ tab: PhoneTab, _ name: String, _ symbol: String) -> some View {
        let isSelected = state.phoneTab == tab
        return Button {
            state.phoneTab = tab
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isSelected ? Theme.accent : Theme.textSecondary)
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The session in the bar, like the Music app's mini player: its type in a
/// ring for how far it has got, and its clock. Tapping it opens the session's
/// own page, where its controls are. While the desk wants changing, it asks
/// that instead, and tapping it makes the change.
private struct SessionToolbarItem: View {
    let state: AppState

    var body: some View {
        if let prompt = state.posturePrompt {
            Button {
                state.acceptPostureSwitch()
            } label: {
                HStack(spacing: 8) {
                    TypeIcon(symbol: prompt.icon, size: 15)
                        .foregroundStyle(state.activeColor)
                    Text(prompt == .stand ? "Stand up" : "Sit down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
            }
            .accessibilityLabel(prompt == .stand ? "Time to stand up. Stand up." : "Time to sit down. Sit down.")
        } else if let session = state.activeSession,
                  let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            sessionButton(session: session, config: config)
        }
    }

    private func sessionButton(session: Session, config: SessionTypeConfig) -> some View {
        // Reading `remaining` ties the item to the timer's tick.
        let _ = state.timerEngine.remaining
        return Button {
            state.activePanel = .activeSession
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(config.color.opacity(0.25), lineWidth: 2.5)
                    Circle()
                        .trim(from: 0, to: state.isInOvertime ? 1 : session.progress)
                        .stroke(config.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    TypeIcon(symbol: config.icon, size: 11)
                        .foregroundStyle(config.color)
                }
                .frame(width: 26, height: 26)
                Text(config.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(sessionClockText(state: state, session: session))
                    .font(.system(size: 15, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(state.isInOvertime ? config.color : Theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
        .accessibilityLabel("\(config.name), \(sessionClockText(state: state, session: session)). Open the session.")
    }
}
#endif
