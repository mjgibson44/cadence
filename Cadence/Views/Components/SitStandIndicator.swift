import SwiftUI

struct SitStandIndicator: View {
    let manager: SitStandManager
    let onToggle: () -> Void

    var body: some View {
        if manager.isActive {
            VStack(spacing: 12) {
                // Toggle button row
                Button(action: onToggle) {
                    HStack(spacing: 6) {
                        Image(systemName: manager.currentPhase.next.icon)
                            .font(.system(size: 13, weight: .medium))
                        Text("Switch to \(manager.currentPhase.next.label.lowercased())")
                            .font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(manager.currentPhase == .stand ? .green.opacity(0.15) : Color.secondary.opacity(0.12))
                    .foregroundColor(manager.currentPhase == .stand ? .green : .primary)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)

                // Stats row
                HStack(spacing: 20) {
                    // Phase countdown
                    VStack(spacing: 2) {
                        Text(manager.phaseRemaining > 0 ? TimeFormatting.mmss(manager.phaseRemaining) : "Done")
                            .font(.caption.weight(.semibold).monospacedDigit())
                        Text(manager.currentPhase == .sit ? "until stand" : "until sit")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Divider()
                        .frame(height: 24)

                    // Sitting time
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

                    // Standing time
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
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.06))
            )
        }
    }
}
