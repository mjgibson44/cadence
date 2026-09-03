import CoreGraphics

/// Reads a drag on a period page as a swipe between periods — or as nothing:
/// a scroll of the page's list, a tap that wandered.
///
/// Kept out of the view so the thresholds can be tested, and so the pages
/// agree on what counts as a swipe.
enum SwipeNavigation {
    /// How far a touch moves before the gesture reports at all, so a tap on
    /// a row never starts one.
    static let minimumDistance: CGFloat = 20
    /// A deliberate swipe: the finger travelled this far sideways.
    static let travel: CGFloat = 60
    /// A quick flick: it hadn't gone that far yet, but was heading there.
    static let flick: CGFloat = 200
    /// Sideways has to clearly beat vertical, so a diagonal scroll of the
    /// day's list doesn't turn the page under it.
    static let dominance: CGFloat = 1.5

    /// Whether a drag has committed to being sideways rather than to
    /// scrolling whatever is under it. What the page waits for before it
    /// starts to follow the finger.
    static func isSideways(_ translation: CGSize) -> Bool {
        let dx = translation.width
        return dx != 0 && abs(dx) > abs(translation.height) * dominance
    }

    /// +1 to step forward (the finger moved left, pulling the next period
    /// in), -1 to step back, nil when the drag wasn't a swipe.
    static func step(translation: CGSize, predictedEnd: CGSize) -> Int? {
        let dx = translation.width
        guard isSideways(translation) else { return nil }
        let flicked = abs(predictedEnd.width) >= flick && (predictedEnd.width < 0) == (dx < 0)
        guard abs(dx) >= travel || flicked else { return nil }
        return dx < 0 ? 1 : -1
    }
}
