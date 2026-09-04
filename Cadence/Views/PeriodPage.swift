import SwiftUI

/// The body of a period page, under its nav bar: the content, told how much
/// room it has.
///
/// The pages draw themselves to fit rather than scroll sideways — a day's
/// grid sizes its cells to the window, a year's card lays its months out
/// across it — so each one needs the size it is being given before it can be
/// built.
struct PeriodPage<Content: View>: View {
    @ViewBuilder let page: (_ size: CGSize) -> Content

    var body: some View {
        GeometryReader { geo in
            page(geo.size)
        }
        // Belt and braces: a page that measures itself wrong should be
        // clipped, not allowed to spill over the bar above it.
        .clipped()
    }
}
