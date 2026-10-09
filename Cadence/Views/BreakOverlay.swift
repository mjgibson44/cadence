#if os(macOS)
import AppKit
import SwiftUI

/// The break, on every display: black, with a light breathing at the centre
/// in time with the break's loop, and the clock and the controls along the
/// bottom. It covers the work rather than trying to lock it — the sandbox
/// can't stop a keystroke reaching another app, and doesn't need to: out of
/// sight is most of it.
///
/// The way out is deliberate — end the break, or take it down five minutes
/// at a time.
final class BreakOverlay {
    private var windows: [NSWindow] = []

    var isShowing: Bool { !windows.isEmpty }

    func show(state: AppState) {
        guard windows.isEmpty, !SyncService.isRunningTests else { return }
        for screen in NSScreen.screens {
            let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless],
                                       backing: .buffered, defer: false, screen: screen)
            // Above full-screen apps and every Space, the way a screen saver is.
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isOpaque = true
            window.backgroundColor = .black
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: BreakOverlayView(state: state))
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            windows.append(window)
        }
        windows.first?.makeKey()
    }

    func hide() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }
}

/// Borderless windows can't take key by default; this one should, so its
/// buttons answer the first click.
private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

struct BreakOverlayView: View {
    let state: AppState

    var body: some View {
        ZStack {
            // Every display draws the same moment of the same breath: the
            // loop's place is the one clock they all read.
            BreathingGrid(style: state.preferences.breathingStyle) { state.breathingLoop.level(at: $0) }
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                if state.breakInterrupted {
                    Text("Hands off the keyboard — nothing needs you for a few minutes.")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.textSecondary)
                }
                HStack(spacing: 20) {
                    ChipButton(label: "-5m") { state.subtractFiveMinutes() }
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(state.activeSession.map { TimeFormatting.sessionClock($0.remaining) } ?? "")
                            .font(.system(size: 34, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                            .frame(minWidth: 120)
                    }
                    ChipButton(label: "+5m") { state.addFiveMinutes() }
                }
                HStack(spacing: 12) {
                    breakSoundChips(state: state)
                    ChipButton(label: "End break") { state.endBreakEarly() }
                }
            }
            .padding(.bottom, 56)
        }
        .background(Color.black)
    }
}

/// The break's sound, the same chips on the overlay and on the session's bar:
/// the loop on or off, the playlist when there's one to switch to, and Music
/// itself when it's playing or is what the break plays.
@ViewBuilder
func breakSoundChips(state: AppState) -> some View {
    ChipButton(label: state.breathingLoop.isPlaying ? "Stop breathing loop" : "Start breathing loop") {
        state.toggleBreathingLoop()
    }
    if state.offersBreakPlaylist {
        ChipButton(label: "Start playlist") { state.startBreakPlaylist() }
    }
    if state.breakMusic.isPlaying || state.preferences.breakSound == .playlist {
        ChipButton(label: state.breakMusic.isPlaying ? "Pause music" : "Play music") {
            state.toggleMusic()
        }
    }
}
#endif
