import SwiftUI

@main
struct CadenceApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        Window("Cadence", id: "main") {
            ContentView(state: appState)
                .preferredColorScheme(appState.resolvedColorScheme)
                .onAppear {
                    appState.bringWindowToFront = {
                        for window in NSApp.windows where window.title == "Cadence" {
                            window.makeKeyAndOrderFront(nil)
                        }
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: Constants.UI.radialClockDefaultSize, height: Constants.UI.radialClockDefaultSize)

        MenuBarExtra {
            if appState.timerEngine.isRunning, let session = appState.activeSession {
                Text("\(session.mode.label): \(TimeFormatting.mmss(appState.timerEngine.remaining))")
                Divider()
            }
            Button("Open Cadence") {
                appState.bringWindowToFront?()
            }
            .keyboardShortcut("o")
            Divider()
            Button("Quit Cadence") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        } label: {
            HStack(spacing: 4) {
                Image(systemName: appState.menuBarIcon)
                if let timerText = appState.menuBarTimerText {
                    Text(timerText)
                        .monospacedDigit()
                }
            }
        }
    }
}
