import SwiftUI

struct IdleNudgeView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 12) {
                Image(systemName: "bell.badge")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(.orange)

                Text("No session running")
                    .font(.title3.weight(.semibold))

                Text("You've been at your computer for a while without a session. Want to start one?")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }

            Spacer()

            VStack(spacing: 8) {
                Button {
                    state.dismissIdleNudge()
                } label: {
                    Text("Start a Session")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    state.dismissIdleNudge()
                } label: {
                    Text("Not now")
                        .font(.system(.body, design: .rounded, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
