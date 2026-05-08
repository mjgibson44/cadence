import SwiftUI

struct CustomDurationInput: View {
    @Binding var text: String
    let isActive: Bool
    let onActivate: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            TextField("Custom", text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .onTapGesture { onActivate() }
            Text("min")
                .font(.system(.caption, design: .rounded, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor.opacity(0.7) : .secondary)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: Constants.UI.durationButtonHeight)
        .background(isActive ? Color.accentColor.opacity(0.2) : isHovered ? Color.secondary.opacity(0.15) : Color(nsColor: .controlBackgroundColor))
        .foregroundColor(isActive ? .accentColor : .primary)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isActive ? Color.accentColor.opacity(0.4) : Color.secondary.opacity(0.2), lineWidth: 1)
        )
        .onHover { isHovered = $0 }
        .onChange(of: text) {
            if !text.isEmpty {
                onActivate()
            }
        }
    }
}
