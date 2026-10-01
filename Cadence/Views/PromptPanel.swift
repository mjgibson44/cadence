#if os(macOS)
import AppKit
import SwiftUI

/// The interruption, in the top-right corner of the screen you're on — like a
/// notification, but it stays until it's answered, and its buttons answer it.
/// Cadence's own window is usually behind whatever you're working in, so a
/// prompt that only lived there went unseen while the plan moved on without
/// you.
///
/// It never takes the keyboard: the panel doesn't activate Cadence and
/// doesn't become key, so typing carries on into the app you're in. It
/// floats over full-screen apps and every Space, and steps aside while
/// Cadence itself is in front, where the bar shows the same thing.
final class PromptPanel {
    var onActivationChange: (() -> Void)?

    private var panel: NSPanel?
    private var hosting: NSHostingView<PromptPanelView>?
    private var observers: [NSObjectProtocol] = []

    static let width: CGFloat = 360
    static let margin: CGFloat = 14

    init() {
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in self?.onActivationChange?()
            })
        }
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func update(isNeeded: Bool, state: AppState) {
        guard isNeeded, !NSApp.isActive else {
            panel?.orderOut(nil)
            return
        }
        if panel == nil { make(state: state) }
        guard let panel, let hosting else { return }
        // Its height follows what it's asking; re-read every time.
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }
        panel.setFrame(NSRect(x: visible.maxX - Self.width - Self.margin,
                              y: visible.maxY - size.height - Self.margin,
                              width: Self.width, height: size.height),
                       display: true)
        panel.orderFrontRegardless()
    }

    private func make(state: AppState) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 120),
                            styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        let hosting = FirstClickHostingView(rootView: PromptPanelView(state: state))
        panel.contentView = hosting
        self.panel = panel
        self.hosting = hosting
    }
}

/// Answers the first click, though the panel is never the key window —
/// otherwise every button would need two.
private final class FirstClickHostingView: NSHostingView<PromptPanelView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct PromptPanelView: View {
    let state: AppState

    var body: some View {
        Group {
            if let interruption = state.interruption {
                content(interruption)
            }
        }
        .padding(16)
        .frame(width: PromptPanel.width, alignment: .leading)
        .background(Theme.surface)
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.divider, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func content(_ interruption: AppState.Interruption) -> some View {
        switch interruption {
        case .offer(let offer):
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(offer.fireAt.timeIntervalSince(context.date).rounded(.up)))
                layout(typeId: offer.block.typeId,
                       title: "\(offer.block.title) in 0:\(String(format: "%02d", left))",
                       detail: "\(offer.block.title) until \(TimeFormatting.compactClock(of: offer.block.end)), as planned.") {
                    ChipButton(label: "Start now", prominent: true) { state.startPilotOfferNow() }
                    ChipButton(label: "+10m") { state.skipPilotOffer(snooze: true) }
                    ChipButton(label: "Skip") { state.skipPilotOffer(snooze: false) }
                }
            }
        case .departure(let due):
            layout(typeId: due.block.typeId,
                   title: "\(due.block.title) is due",
                   detail: "Go when you’re ready — it starts when you step away.") {
                ChipButton(label: "Start now", prominent: true) { state.startDepartureNow() }
                ChipButton(label: "+10m") { state.snoozeDeparture() }
                ChipButton(label: "Skip") { state.skipDeparture() }
            }
        case .away(let away):
            layout(typeId: nil, icon: "figure.walk",
                   title: "Away \(TimeFormatting.compactRange(from: away.from, to: away.to))",
                   detail: "Was that…") {
                ForEach(away.typeIds, id: \.self) { typeId in
                    if let config = state.sessionTypeStore.config(for: typeId) {
                        ChipButton(label: config.name) { state.answerAway(typeId: typeId) }
                    }
                }
                ChipButton(label: "Neither") { state.answerAway(typeId: nil) }
            }
        case .posture(let phase):
            layout(typeId: nil, icon: phase.icon,
                   title: phase == .stand ? "Time to stand up" : "Time to sit down",
                   detail: phase == .stand ? "Your sitting stretch is over." : "Your standing stretch is over.") {
                ChipButton(label: phase == .stand ? "Stand up" : "Sit down", prominent: true) {
                    state.acceptPostureSwitch()
                }
                ChipButton(label: "Later") { state.dismissPosturePrompt() }
            }
        }
    }

    private func layout<Buttons: View>(typeId: String?, icon: String? = nil, title: String, detail: String,
                                       @ViewBuilder buttons: () -> Buttons) -> some View {
        let config = typeId.flatMap { state.sessionTypeStore.displayConfig(for: $0) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(config?.color ?? Theme.accent)
                    .frame(width: 30, height: 30)
                    .overlay {
                        TypeIcon(symbol: config?.icon ?? icon ?? "bell", size: 15)
                            .foregroundStyle(Theme.onFill)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .monospacedDigit()
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            FlowLayout(spacing: 8) { buttons() }
                .padding(.leading, 42)
        }
    }
}
#endif
