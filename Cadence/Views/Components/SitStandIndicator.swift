import SwiftUI

struct SitStandIndicator: View {
    let manager: SitStandManager
    /// When true, the switch button shrinks to "Switch" and sits inline with
    /// the timers on a single row (used in the space-constrained clock card).
    var compact: Bool = false
    let onToggle: () -> Void

    var body: some View {
        if manager.isActive {
            Group {
                if compact {
                    HStack(spacing: 12) {
                        switchButton
                        Divider().frame(height: 24)
                        phaseCountdown
                        sittingStat
                        standingStat
                    }
                } else {
                    VStack(spacing: 12) {
                        switchButton
                        HStack(spacing: 20) {
                            phaseCountdown
                            Divider().frame(height: 24)
                            sittingStat
                            standingStat
                        }
                    }
                }
            }
            .padding(compact ? 12 : 16)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.06))
            )
        }
    }

    // MARK: - Pieces

    private var switchButton: some View {
        Button(action: onToggle) {
            HStack(spacing: 5) {
                Image(systemName: manager.currentPhase.next.icon)
                    .font(.system(size: compact ? 12 : 13, weight: .medium))
                Text(compact ? "Switch" : "Switch to \(manager.currentPhase.next.label.lowercased())")
                    .font(.caption.weight(.semibold))
            }
            .frame(maxWidth: compact ? nil : .infinity)
            .frame(height: compact ? 30 : 32)
            .padding(.horizontal, compact ? 12 : 0)
            .background(manager.currentPhase == .stand ? .green.opacity(0.15) : Color.secondary.opacity(0.12))
            .foregroundColor(manager.currentPhase == .stand ? .green : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private var phaseCountdown: some View {
        VStack(spacing: 2) {
            Text(manager.phaseRemaining > 0 ? TimeFormatting.mmss(manager.phaseRemaining) : "Done")
                .font(.caption.weight(.semibold).monospacedDigit())
            Text(manager.currentPhase == .sit ? "until stand" : "until sit")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var sittingStat: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "chair.fill")
                    .font(.caption2)
                Text(TimeFormatting.mmss(manager.totalSittingSeconds))
                    .font(.caption.monospacedDigit())
            }
            .foregroundStyle(manager.currentPhase == .sit ? .primary : .secondary)
            Text("sitting")
                .font(.caption2)
                .foregroundStyle(manager.currentPhase == .sit ? .secondary : .tertiary)
        }
    }

    private var standingStat: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "figure.stand")
                    .font(.caption2)
                Text(TimeFormatting.mmss(manager.totalStandingSeconds))
                    .font(.caption.monospacedDigit())
            }
            .foregroundColor(manager.currentPhase == .stand ? .green : .green.opacity(0.5))
            Text("standing")
                .font(.caption2)
                .foregroundStyle(manager.currentPhase == .stand ? .secondary : .tertiary)
        }
    }
}
