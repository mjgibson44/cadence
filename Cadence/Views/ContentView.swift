import SwiftUI

struct ContentView: View {
    @Bindable var state: AppState
    @AppStorage("cadence.rightPanelVisible") private var rightPanelVisible: Bool = true

    private var showsRightPanel: Bool {
        rightPanelVisible && (state.currentScreen == .starting || state.currentScreen == .active)
    }

    var body: some View {
        Group {
            if state.currentScreen == .settings {
                SettingsView(state: state)
            } else {
                HStack(spacing: 0) {
                    middleColumn
                        .frame(maxWidth: Constants.UI.mainColumnMaxWidth)
                        .frame(maxWidth: .infinity)

                    if showsRightPanel {
                        StatsColumn(state: state)
                            .frame(width: Constants.UI.statsColumnWidth)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: showsRightPanel)
            }
        }
        .frame(minWidth: Constants.UI.mainContentWidth + 60, minHeight: Constants.UI.popoverMinHeight)
        .background(Color(nsColor: .textBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.statsStore.ensureToday()
        }
    }

    private var middleColumn: some View {
        // Middle area fills available width. Each view is responsible for
        // letting its header span full width while keeping body content
        // visually constrained.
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
            case .idleNudge:
                IdleNudgeView(state: state)
            case .settings:
                EmptyView()
            }
        }
    }
}

/// Wrap content so it sits at most `Constants.UI.mainContentWidth` wide and
/// centers horizontally inside any larger container.
struct CenteredContent<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            content()
                .frame(maxWidth: Constants.UI.mainContentWidth)
            Spacer(minLength: 0)
        }
    }
}

struct SettingsButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(isHovered ? Color.secondary.opacity(0.1) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

struct SidebarToggleButton: View {
    @AppStorage("cadence.rightPanelVisible") private var isOpen: Bool = true
    @State private var isHovered = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            Image(systemName: isOpen ? "sidebar.right" : "sidebar.left")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(isHovered ? Color.secondary.opacity(0.1) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isOpen ? "Hide sidebar" : "Show sidebar")
    }
}
