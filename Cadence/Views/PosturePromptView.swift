import SwiftUI

struct PosturePromptView: View {
    let suggestedPhase: PosturePhase
    let currentPhase: PosturePhase
    let onAccept: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: suggestedPhase.icon)
                .font(.system(size: 48))
                .foregroundColor(suggestedPhase == .stand ? .green : .blue)

            VStack(spacing: 6) {
                Text("Time to \(suggestedPhase.label.lowercased())!")
                    .font(.title3.weight(.semibold))

                Text(suggestedPhase == .stand
                     ? "You've been sitting for 50 minutes.\nStand up and stretch!"
                     : "You've been standing for 10 minutes.\nFeel free to sit down.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Spacer()

            VStack(spacing: 8) {
                Button(action: onAccept) {
                    Text("Switch to \(suggestedPhase.label.lowercased())")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                }
                .buttonStyle(.borderedProminent)
                .tint(suggestedPhase == .stand ? .green : .blue)

                Button(action: onDismiss) {
                    Text("Stay \(currentPhase.label) for +10m")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
    }
}
