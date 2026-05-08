import SwiftUI

struct CountdownDisplay: View {
    let remaining: TimeInterval
    let color: Color

    var body: some View {
        Text(TimeFormatting.mmss(remaining))
            .font(.system(size: Constants.UI.countdownFontSize, weight: .light, design: .rounded))
            .monospacedDigit()
            .foregroundColor(color)
            .contentTransition(.numericText())
            .animation(.linear(duration: 0.15), value: Int(remaining))
    }
}
