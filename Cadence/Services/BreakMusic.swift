#if os(macOS)
import AppKit
import Observation

/// Music during a break: your playlist from the Music app, shuffled, when a
/// break starts, and paused when it's over — but only music Cadence started.
/// Something you were already listening to is left exactly as it was.
///
/// Talks to Music over Apple Events, inside the two access groups Music
/// declares for this (playback, and reading playlist names), so the sandbox
/// lets it through and macOS asks once whether Cadence may control Music.
@Observable
final class BreakMusic {
    /// Why the last attempt failed, in words — shown in Settings, since a
    /// refused permission otherwise looks exactly like silence.
    private(set) var problem: String?
    /// Cadence started what's playing, so Cadence may pause it.
    private(set) var isPlayingForBreak = false

    private static let bundleId = "com.apple.Music"

    private var isMusicRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleId).isEmpty
    }

    /// Plays `playlist` shuffled, or whatever's queued when it's empty.
    func play(playlist: String) {
        guard !SyncService.isRunningTests else { return }
        let name = playlist.trimmingCharacters(in: .whitespaces)
        let source = name.isEmpty
            ? "tell application id \"com.apple.Music\" to play"
            : """
            tell application id "com.apple.Music"
                set shuffle enabled to true
                play playlist "\(Self.escaped(name))"
            end tell
            """
        // Main queue, as NSAppleScript requires, but after the current turn:
        // starting Music can take a moment, and the break shouldn't wait on it.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.run(source) { self.isPlayingForBreak = true }
        }
    }

    /// Pauses the music this break started; anything else is left alone.
    func pauseIfStartedByBreak() {
        guard isPlayingForBreak else { return }
        isPlayingForBreak = false
        guard !SyncService.isRunningTests, isMusicRunning else { return }
        DispatchQueue.main.async { [weak self] in
            _ = self?.run("tell application id \"com.apple.Music\" to pause")
        }
    }

    /// Your playlists' names, for the picker in Settings.
    ///
    /// Asked for as `playlists` of the application, not `user playlists`:
    /// Music only lists the former under the library-read access group the
    /// sandbox lets Cadence use, and asking for the latter is refused as a
    /// privilege violation. The library itself is one of them, and isn't a
    /// playlist anyone means, so it's left out.
    func playlists() -> [String] {
        guard !SyncService.isRunningTests,
              let result = runForResult("tell application id \"com.apple.Music\" to get name of playlists")
        else { return [] }
        var seen = Set<String>()
        return (0..<result.numberOfItems)
            .compactMap { result.atIndex($0 + 1)?.stringValue }
            .filter { $0 != "Library" && seen.insert($0).inserted }
    }

    @discardableResult
    private func run(_ source: String) -> Bool {
        runForResult(source) != nil
    }

    private func runForResult(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int
            problem = code == -1743
                ? "Lantern isn’t allowed to control Music. Turn it on in System Settings → Privacy & Security → Automation."
                : (error[NSAppleScript.errorMessage] as? String) ?? "Music didn’t respond."
            return nil
        }
        problem = nil
        return result
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
#endif
