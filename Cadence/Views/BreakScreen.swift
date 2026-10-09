#if os(iOS)
import SwiftUI

/// The break on the phone: the Mac's overlay in miniature — black, the light
/// breathing at the centre in time with the loop, and the clock and the
/// controls along the bottom. The running session's page shows this while a
/// break is on, and a break started here opens on it.
///
/// The screen stays awake while it's up, so the light doesn't go dark
/// partway through a breath.
struct BreakScreen: View {
    let state: AppState

    var body: some View {
        GeometryReader { proxy in
            BreathingGrid(pitch: BreathingGrid.pitch(fitting: proxy.size)) {
                state.breathingLoop.level(at: $0)
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .topTrailing) {
            ChipIconButton(symbol: "arrow.down.right.and.arrow.up.left", label: "Collapse") {
                state.activePanel = nil
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .overlay(alignment: .bottom) { controls }
        .background(Color.black)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var controls: some View {
        VStack(spacing: 18) {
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
                ChipButton(label: state.breathingLoop.isPlaying ? "Stop sound" : "Play sound") {
                    state.toggleBreathingLoop()
                }
                ChipButton(label: "End break") { state.endBreakEarly() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 32)
    }
}
#endif
