import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct CadenceApp: App {
    @State private var appState: AppState = {
        // Before any store reads UserDefaults.
        LegacyDefaults.migrateIfNeeded()
        return AppState()
    }()

    var body: some Scene {
        #if os(macOS)
        macScene
        #else
        WindowGroup {
            RootView(state: appState)
                .preferredColorScheme(.dark)
        }
        #endif
    }

    #if os(macOS)
    @SceneBuilder private var macScene: some Scene {

        Window("Cadence", id: "main") {
            RootView(state: appState)
                .preferredColorScheme(.dark)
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
        .defaultSize(width: Constants.UI.defaultWindowWidth, height: Constants.UI.defaultWindowHeight)

        MenuBarExtra {
            if let session = appState.activeSession,
               let config = appState.sessionTypeStore.config(for: session.typeId) {
                if appState.isInOvertime {
                    Text("\(config.name): +\(TimeFormatting.mmss(session.overtime)) over")
                } else {
                    Text("\(config.name): \(TimeFormatting.mmss(appState.timerEngine.remaining))")
                }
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
                // The same resolution the rest of the app uses, so the type
                // you picked in the icon catalog is the one in the menu bar —
                // most of the catalog has no SF Symbol standing behind it.
                if let asset = TypeIcon.asset(for: appState.menuBarIcon) {
                    Image(asset)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                } else {
                    Image(systemName: appState.menuBarIcon)
                }
                if let timerText = appState.menuBarTimerText {
                    Text(timerText)
                        .monospacedDigit()
                }
            }
        }
    }

    #endif
}
