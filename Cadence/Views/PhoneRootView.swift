#if os(iOS)
import SwiftUI

/// The phone's shell, after Apple's Fitness app: a tab bar along the bottom
/// — Home, the Day, + and Search — and, while a session runs, the session
/// riding just above it. Settings is the gear in Home's top corner.
///
/// The Mac keeps its own shell, `RootView`; both wear `AppChrome`, so the
/// panels, the reflection prompt and the first run behave the same on each.
struct PhoneRootView: View {
    @Bindable var state: AppState
    /// What was picked from the + menu, done once the menu has gone.
    @State private var chosenAdd: AddMenuItem?

    var body: some View {
        TabView(selection: selection) {
            Tab("Home", systemImage: "square.grid.2x2.fill", value: PhoneTab.home) {
                HomeView(state: state)
                    .sessionInset(state)
            }
            Tab("Day", systemImage: "calendar", value: PhoneTab.day) {
                DayView(state: state)
                    .background(Theme.background.ignoresSafeArea())
                    .sessionInset(state)
            }
            Tab("Add", systemImage: "plus", value: PhoneTab.add) {
                Theme.background.ignoresSafeArea()
            }
            Tab(value: PhoneTab.search, role: .search) {
                PhoneSearchView(state: state)
                    .sessionInset(state)
            }
        }
        .tint(Theme.accent)
        .sessionAccessory(state)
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

    /// + is an action, not a page: choosing it opens the add menu and leaves
    /// the tab where it was.
    private var selection: Binding<PhoneTab> {
        Binding(
            get: { state.phoneTab },
            set: { tab in
                if tab == .add {
                    state.isAddMenuOpen = true
                } else {
                    state.phoneTab = tab
                }
            }
        )
    }
}

/// The Search tab: the field the system gives a search tab, and every entry
/// that matches it. A hit opens its day on the Day tab.
private struct PhoneSearchView: View {
    let state: AppState
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                SearchResultsList(state: state, query: query)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            }
            // The keyboard covers half a phone; the first scroll of the
            // results puts it away.
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Search entries")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
        }
    }
}

// MARK: - The running session

extension View {
    /// The running session above the tab bar, where the system can put it:
    /// the bar's own accessory, from 26.1.
    fileprivate func sessionAccessory(_ state: AppState) -> some View {
        modifier(SessionAccessory(state: state))
    }

    /// Before 26.1 there's no accessory, so each tab carries the session at
    /// the foot of its own page instead.
    fileprivate func sessionInset(_ state: AppState) -> some View {
        modifier(SessionInset(state: state))
    }
}

/// Whether there's anything to ride above the tabs: a session running, or the
/// desk asking to change.
private func showsSession(_ state: AppState) -> Bool {
    state.activeSession != nil || state.posturePrompt != nil
}

private struct SessionAccessory: ViewModifier {
    let state: AppState

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: showsSession(state)) {
                SessionAccessoryBar(state: state)
            }
        } else {
            content
        }
    }
}

private struct SessionInset: ViewModifier {
    let state: AppState

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                if showsSession(state) {
                    SessionAccessoryBar(state: state)
                        .frame(height: 52)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
            }
        }
    }
}

/// The session in one line, like the Music app's mini player: its type, its
/// clock, and a ring for how far it has got. Tapping it opens the session's
/// own page, where its controls are. While the desk wants changing, it asks
/// that instead.
private struct SessionAccessoryBar: View {
    let state: AppState

    var body: some View {
        if let prompt = state.posturePrompt {
            postureRow(prompt)
        } else if let session = state.activeSession,
                  let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            sessionRow(session: session, config: config)
        }
    }

    private func sessionRow(session: Session, config: SessionTypeConfig) -> some View {
        // Reading `remaining` ties the row to the timer's tick.
        let _ = state.timerEngine.remaining
        return Button {
            state.activePanel = .activeSession
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(config.color.opacity(0.25), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: state.isInOvertime ? 1 : session.progress)
                        .stroke(config.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    TypeIcon(symbol: config.icon, size: 13)
                        .foregroundStyle(config.color)
                }
                .frame(width: 30, height: 30)
                Text(config.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(sessionClockText(state: state, session: session))
                    .font(.system(size: 16, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(state.isInOvertime ? config.color : Theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(config.name), \(sessionClockText(state: state, session: session)). Open the session.")
    }

    private func postureRow(_ prompt: PosturePhase) -> some View {
        HStack(spacing: 12) {
            TypeIcon(symbol: prompt.icon, size: 16)
                .foregroundStyle(state.activeColor)
                .frame(width: 30, height: 30)
            Text("Time to \(prompt == .stand ? "stand up" : "sit down")")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Button(prompt == .stand ? "Stand" : "Sit") { state.acceptPostureSwitch() }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(state.activeColor)
            Button {
                state.dismissPosturePrompt()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel("Not now")
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
