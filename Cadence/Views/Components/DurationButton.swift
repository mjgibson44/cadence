import SwiftUI

struct DurationButton: View {
    let minutes: Int
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(TimeFormatting.durationLabel(minutes: minutes))
                .font(.system(.body, design: .rounded, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: Constants.UI.durationButtonHeight)
                .background(isSelected ? Color.accentColor.opacity(0.2) : isHovered ? Color.secondary.opacity(0.15) : Color(nsColor: .controlBackgroundColor))
                .foregroundColor(isSelected ? .accentColor : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isSelected ? Color.accentColor.opacity(0.4) : Color.secondary.opacity(0.2), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
