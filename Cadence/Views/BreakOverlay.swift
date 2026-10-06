#if os(macOS)
import AppKit
import SwiftUI

/// The break, on every display: a dark sheet over everything, with the time
/// left and a line about doing nothing. It covers the work rather than
/// trying to lock it — the sandbox can't stop a keystroke reaching another
/// app, and doesn't need to: out of sight is most of it.
///
/// Two ways out, both deliberate: end the break, or one more minute to finish
/// a thought (once per break).
final class BreakOverlay {
    private var windows: [NSWindow] = []
    private var reshow: Timer?
    private(set) var hasDeferred = false

    var isShowing: Bool { !windows.isEmpty }

    func show(state: AppState) {
        guard windows.isEmpty, !SyncService.isRunningTests else { return }
        for screen in NSScreen.screens {
            let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless],
                                       backing: .buffered, defer: false, screen: screen)
            // Above full-screen apps and every Space, the way a screen saver is.
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: BreakOverlayView(state: state))
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            windows.append(window)
        }
        windows.first?.makeKey()
    }

    func hide() {
        reshow?.invalidate()
        reshow = nil
        windows.forEach { $0.orderOut(nil) }
        windows = []
    }

    /// A new break gets its own "one more minute".
    func reset() {
        hide()
        hasDeferred = false
    }

    /// Out of the way for a minute, then back.
    func deferOneMinute(state: AppState) {
        guard !hasDeferred else { return }
        hasDeferred = true
        hide()
        let timer = Timer(timeInterval: 60, repeats: false) { [weak self, weak state] _ in
            guard let self, let state, state.isOnNothingBreak, !state.isInOvertime else { return }
            self.show(state: state)
        }
        RunLoop.main.add(timer, forMode: .common)
        reshow = timer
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
            Theme.background.opacity(0.96).ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.typePurple)
                Text("Break")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(state.activeSession.map { TimeFormatting.sessionClock($0.remaining) } ?? "")
                        .font(.system(size: 64, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(state.breakInterrupted
                     ? "Hands off the keyboard — nothing needs you for a few minutes."
                     : "Nothing to do. Look away, stand up, breathe.")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 12) {
                    if state.offersBreakPlaylist {
                        ChipButton(label: "Start playlist") { state.startBreakPlaylist() }
                    }
                    ChipButton(label: state.breakMusic.isPlaying ? "Pause music" : "Play music") {
                        state.toggleMusic()
                    }
                    if !state.breakOverlayHasDeferred {
                        ChipButton(label: "1 more minute") { state.deferBreakOverlay() }
                    }
                    ChipButton(label: "End break") { state.endBreakEarly() }
                }
                .padding(.top, 12)
            }
        }
    }
}
#endif
