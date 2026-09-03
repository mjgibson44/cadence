import SwiftUI

/// The page's half of a swipe: the period being left slides off the way the
/// finger went, and the one arriving follows it in. Paired with
/// `SwipeNavigation`, which decides whether a drag was a swipe at all.
enum PeriodSlide {
    /// Short enough that the page has landed by the time the finger is off
    /// it, eased out so it arrives rather than stops.
    static let animation: Animation = .easeOut(duration: 0.28)
}

extension View {
    /// Slides this page in and out sideways when `key` changes — `direction`
    /// +1 for a step forward, -1 for one back, so the page leaves the way the
    /// swipe went. Only animates inside `withAnimation`, so the arrows still
    /// swap the page where it stands.
    ///
    /// A phone gesture, so this is nothing on the Mac: there the pages have
    /// no swipe to follow.
    func periodSlide(direction: Int, key: some Hashable) -> some View {
        #if os(iOS)
        // Stacked rather than stacked-up: through the animation both periods
        // exist, and a ZStack keeps them in the one slot instead of laying
        // the old one out above the new. Clipped, so neither is seen outside
        // the page it is sliding through.
        return ZStack {
            self
                .id(key)
                .transition(.asymmetric(
                    insertion: .move(edge: direction > 0 ? .trailing : .leading),
                    removal: .move(edge: direction > 0 ? .leading : .trailing)
                ))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        #else
        return self
        #endif
    }
}
