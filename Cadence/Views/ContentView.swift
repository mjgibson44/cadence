import SwiftUI

struct ContentView: View {
    @Bindable var state: AppState

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < Constants.UI.compactLayoutWidth

            RadialClockView(state: state)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // On small screens Settings takes over the whole window rather
                // than appearing as a cramped modal sheet.
                .overlay {
                    if compact && state.currentScreen == .settings {
                        SettingsView(state: state)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .sheet(isPresented: settingsSheetPresented(compact: compact)) {
                    SettingsView(state: state)
                        .frame(minWidth: 620, minHeight: 680)
                }
        }
        .frame(minWidth: Constants.UI.radialClockMinWidth, minHeight: Constants.UI.radialClockMinHeight)
        .animation(.easeInOut(duration: 0.2), value: state.currentScreen)
        .onAppear {
            state.onAppear()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.statsStore.ensureToday()
            state.calendarService.refreshNextEvent()
        }
    }

    /// The sheet only drives Settings on larger windows; small ones use the
    /// full-screen overlay above.
    private func settingsSheetPresented(compact: Bool) -> Binding<Bool> {
        Binding(
            get: { !compact && state.currentScreen == .settings },
            set: { isPresented in
                if !isPresented && state.currentScreen == .settings {
                    state.currentScreen = state.activeSession == nil ? .starting : .active
                }
            }
        )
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
