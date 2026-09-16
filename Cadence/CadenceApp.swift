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

        // `.window` rather than the default `.menu`: a menu can only hold
        // menu items, so the running session was one line of disabled text.
        // The cost is that ⌘O and ⌘Q stop being free — hence the explicit
        // buttons inside — and that there is no right-click menu, which would
        // mean hand-rolling an NSStatusItem to get back.
        MenuBarExtra {
            MenuBarPopover(state: appState)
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
        .menuBarExtraStyle(.window)
    }

    #endif
}
