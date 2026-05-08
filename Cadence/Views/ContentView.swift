import SwiftUI

struct ContentView: View {
    @Bindable var state: AppState

    var body: some View {
        Group {
            if state.currentScreen == .settings {
                SettingsView(state: state)
                    .frame(width: Constants.UI.mainContentWidth + Constants.UI.statsColumnWidth)
            } else {
                HStack(spacing: 0) {
                    Group {
                        switch state.currentScreen {
                        case .starting:
                            StartingView(state: state)
                        case .active:
                            ActiveTimerView(state: state)
                        case .posturePrompt:
                            PosturePromptView(
                                suggestedPhase: state.suggestedPosture,
                                currentPhase: state.sitStandManager.currentPhase,
                                onAccept: { state.acceptPostureSwitch() },
                                onDismiss: { state.dismissPosturePrompt() }
                            )
                        case .settings:
                            EmptyView()
                        }
                    }
                    .frame(width: Constants.UI.mainContentWidth)

                    if state.currentScreen == .starting || state.currentScreen == .active {
                        StatsColumn(
                            statsStore: state.statsStore,
                            sessionTypeStore: state.sessionTypeStore,
                            activeSession: state.activeSession
                        )
                        .frame(width: Constants.UI.statsColumnWidth)
                    }
                }
            }
        }
        .frame(minHeight: Constants.UI.popoverMinHeight)
        .background(Color(nsColor: .textBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.statsStore.ensureToday()
        }
    }
}
