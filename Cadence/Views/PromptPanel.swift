#if os(macOS)
import AppKit
import SwiftUI

/// The interruption, in the top-right corner of the screen you're on — like a
/// notification, but it stays until it's answered, and its buttons answer it.
/// Cadence's own window is usually behind whatever you're working in, so a
/// prompt that only lived there went unseen.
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
        // Anywhere but a button opens Cadence, where the same prompt sits in
        // the bar with the day around it. The panel steps aside as the app
        // comes to the front.
        .contentShape(Rectangle())
        .onTapGesture { state.bringWindowToFront?() }
        .help("Open Lantern")
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.divider, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func content(_ interruption: AppState.Interruption) -> some View {
        switch interruption {
        case .offer(let offer):
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let text = state.promptText(for: offer, at: context.date)
                layout(typeId: offer.block.typeId, color: state.promptColor(for: offer),
                       icon: offer.action == .end ? "flag.checkered" : nil,
                       title: text.title, detail: text.detail) {
                    ChipButton(label: text.action, prominent: true, tint: state.promptColor(for: offer)) {
                        state.acceptPilotOffer()
                    }
                    // An anchor's Skip already means "later", so it offers Not
                    // today in place of +10m.
                    if state.offersNotToday(for: offer) {
                        ChipButton(label: "Skip") { state.skipPilotOffer(snooze: false) }
                        ChipButton(label: "Not today") { state.dropPilotOffer() }
                    } else {
                        ChipButton(label: "+10m") { state.skipPilotOffer(snooze: true) }
                        ChipButton(label: state.skipLabel(for: offer)) { state.skipPilotOffer(snooze: false) }
                    }
                }
            }
        case .away(let away):
            layout(typeId: nil, icon: "figure.walk",
                   title: "Away \(TimeFormatting.compactRange(from: away.from, to: away.to))",
                   detail: "Was that…") {
                AwayChoices(state: state, away: away)
            }
        case .posture(let phase):
            layout(typeId: nil, color: state.activeColor, icon: phase.icon,
                   title: phase == .stand ? "Time to stand up" : "Time to sit down",
                   detail: phase == .stand ? "Your sitting stretch is over." : "Your standing stretch is over.") {
                ChipButton(label: phase == .stand ? "Stand up" : "Sit down", prominent: true,
                           tint: state.activeColor) {
                    state.acceptPostureSwitch()
                }
                ChipButton(label: "Later") { state.dismissPosturePrompt() }
            }
        }
    }

    private func layout<Buttons: View>(typeId: String?, color: Color = Theme.accent, icon: String? = nil,
                                       title: String, detail: String,
                                       @ViewBuilder buttons: () -> Buttons) -> some View {
        let config = typeId.flatMap { state.sessionTypeStore.displayConfig(for: $0) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(color)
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
