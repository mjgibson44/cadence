import Foundation

enum MusicLauncher {
    static func playPlaylist(_ name: String) {
        guard !name.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", """
                tell application "Music"
                    activate
                    set shuffle enabled to true
                    set shuffle mode to songs
                    set thePlaylist to playlist "\(name)"
                    set trackCount to count of tracks of thePlaylist
                    set randomIndex to (random number from 1 to trackCount)
                    play track randomIndex of thePlaylist
                end tell
                """]
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                print("[MusicLauncher] Failed to run osascript: \(error)")
            }
        }
    }
}
