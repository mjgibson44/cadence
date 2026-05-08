import SwiftUI

struct UntilTimeInput: View {
    @Binding var untilTime: Date
    let isActive: Bool
    let onActivate: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack {
            Text("Until")
                .font(.system(.body, design: .rounded, weight: .regular))
                .foregroundStyle(isActive ? Color.accentColor.opacity(0.7) : .secondary)
            Spacer()
            DatePicker("", selection: $untilTime, displayedComponents: .hourAndMinute)
                .labelsHidden()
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
        .onTapGesture { onActivate() }
        .onChange(of: untilTime) {
            onActivate()
        }
    }
}
