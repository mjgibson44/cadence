import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct CadenceApp: App {
    @State private var appState: AppState = .live
    #if os(macOS)
    @NSApplicationDelegateAdaptor(PushRelay.self) private var pushRelay
    #else
    @UIApplicationDelegateAdaptor(PushRelay.self) private var pushRelay
    #endif

    var body: some Scene {
        #if os(macOS)
        macScene
        #else
        WindowGroup {
            PhoneRootView(state: appState)
                .preferredColorScheme(.dark)
        }
        #endif
    }

    #if os(macOS)
    @SceneBuilder private var macScene: some Scene {

        Window("Lantern", id: "main") {
            RootView(state: appState)
                .preferredColorScheme(.dark)
                .modifier(WindowOpener(state: appState))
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
            // Its own view, so the clock's tick redraws only the label —
            // read here in the scene's body, it re-ran the whole scene, the
            // main window's views with it, four times a second.
            MenuBarLabel(state: appState)
        }
        .menuBarExtraStyle(.window)
    }

    /// A menu bar label draws its image at the image's own size and ignores
    /// SwiftUI's frame, so the catalog icon came out at its full artwork size
    /// beside the system's glyphs. The size goes on the image itself: 15pt
    /// tall, the height those glyphs are drawn at.
    fileprivate static func menuBarImage(named name: String) -> NSImage {
        guard let source = NSImage(named: name), let image = source.copy() as? NSImage,
              source.size.height > 0 else { return NSImage() }
        let height: CGFloat = 15
        image.size = NSSize(width: height * source.size.width / source.size.height, height: height)
        image.isTemplate = true
        return image
    }

    #endif
}

#if os(macOS)
/// The menu bar's icon and, while a session runs, its clock.
private struct MenuBarLabel: View {
    let state: AppState

    var body: some View {
        HStack(spacing: 4) {
            // The same resolution the rest of the app uses, so the type
            // you picked in the icon catalog is the one in the menu bar —
            // most of the catalog has no SF Symbol standing behind it.
            if let asset = TypeIcon.asset(for: state.menuBarIcon) {
                Image(nsImage: CadenceApp.menuBarImage(named: asset))
            } else {
                Image(systemName: state.menuBarIcon)
            }
            if let timerText = state.menuBarTimerText {
                Text(timerText)
                    .monospacedDigit()
            }
        }
    }
}

/// Gives the app state a way to put the main window in front — reopening it
/// if it's been closed, which bringing forward alone can't do: a closed
/// window is gone, not hidden. The prompt panel and the menu bar both use it.
private struct WindowOpener: ViewModifier {
    let state: AppState
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear {
            state.bringWindowToFront = { [openWindow] in
                let windows = NSApp.windows.filter { $0.title == "Lantern" }
                if windows.isEmpty {
                    openWindow(id: "main")
                } else {
                    windows.forEach { $0.makeKeyAndOrderFront(nil) }
                }
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }
}
#endif

/// Signs the app up for the silent pushes CloudKit sends when another device
/// changes something, and fetches when one lands. `CKSyncEngine` listens for
/// its own pushes too; this is so one that wakes the phone in the background
/// is fetched before the system puts it back to sleep, and says so when done.
final class PushRelay: NSObject {
    private var isSyncing: Bool { !SyncService.isRunningTests && AppState.live.syncService.isCloudEnabled }
}

#if os(macOS)
extension PushRelay: NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard isSyncing else { return }
        NSApplication.shared.registerForRemoteNotifications()
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        guard isSyncing else { return }
        AppState.live.syncService.fetchRemoteChanges()
    }
}
#else
extension PushRelay: UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Before launch finishes: a notification's button that launched the
        // app in the background is delivered to a delegate set by then, and
        // the app's state is what answers it.
        _ = AppState.live
        if isSyncing { application.registerForRemoteNotifications() }
        return true
    }

    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        guard isSyncing else { return completionHandler(.noData) }
        Task { @MainActor in
            await AppState.live.syncService.fetchRemoteChangesNow()
            completionHandler(.newData)
        }
    }
}
#endif

extension AppState {
    /// The one the app runs on. Shared rather than owned by the scene so the
    /// Siri and Shortcuts actions in `LanternIntents.swift` act on the same
    /// stores and running session as the window — they run in this process,
    /// sometimes after the system has launched it in the background with no
    /// scene at all.
    static let live: AppState = {
        // Under tests, before anything reads a setting: a test run mustn't
        // touch the real app's settings or data — see `TestIsolation`.
        TestIsolation.isolateDefaults()
        #if DEBUG
        if ScreenshotDemo.isActive { return ScreenshotDemo.makeState() }
        #endif
        if SyncService.isRunningTests {
            return AppState(statsStore: StatsStore(persisted: false),
                            habitStore: HabitStore(persisted: false),
                            sleepStore: SleepStore(persisted: false),
                            sessionTypeStore: SessionTypeStore(persisted: false),
                            preferences: PreferencesStore(persisted: false))
        }
        // Before any store reads UserDefaults.
        LegacyDefaults.migrateIfNeeded()
        return AppState()
    }()
}
