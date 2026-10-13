import SwiftUI

// The buttons the phone and the Mac share at the edges of every page: one
// small glass group or circle each, the way the 26 releases draw a bar's
// buttons.

extension View {
    /// Liquid Glass where there is some; a material that reads the same way
    /// before it.
    func glassPill(in shape: some Shape = Capsule()) -> some View {
        modifier(GlassPill(shape: shape))
    }
}

private struct GlassPill<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Theme.divider))
        }
    }
}

/// An icon in a group of glass buttons — or alone, in its own circle.
struct GlassIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var isHovered = false

    static let height: CGFloat = 38

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textPrimary.opacity(0.85))
                .frame(width: 40, height: Self.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Settings, in small glass in the corner of every page — in a circle of
/// its own, or grouped after the Day page's calendar. Search lives on the
/// Notes page, the one place it's worth having.
struct UtilityButtons: View {
    let state: AppState
    var showsCalendar = false

    var body: some View {
        if showsCalendar {
            HStack(spacing: 0) {
                DayCalendarButton(state: state)
                settings
            }
            .padding(.horizontal, 4)
            .glassPill()
        } else {
            // The calendar's circle, so a lone button is the same size
            // whichever page it's on.
            settings
                .frame(width: GlassIconButton.height)
                .glassPill(in: Circle())
        }
    }

    private var settings: some View {
        GlassIconButton(symbol: "gearshape", label: "Settings") { state.openUtility(.settings) }
    }
}

/// A word in its own glass capsule, beside the icon buttons — the Habits
/// page's Edit.
struct GlassTextButton: View {
    let label: String
    var help: String? = nil
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textPrimary.opacity(0.85))
                .padding(.horizontal, 16)
                .frame(height: GlassIconButton.height)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassPill()
        .onHover { isHovered = $0 }
        .help(help ?? label)
    }
}
