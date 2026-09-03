import SwiftUI
#if os(iOS)
import UIKit
#endif

/// A page that follows the finger between periods: three of them side by
/// side — the one before, the one being shown, the one after — held in a
/// strip that the drag moves. Pulling left brings the next period in from the
/// edge as it pushes the current one off; letting go carries whichever is
/// mostly on screen the rest of the way and makes it the selected one.
///
/// A phone gesture, so on the Mac this is nothing but the page itself: there
/// the arrows are right at the top of the window, and a mouse drag means
/// selection.
struct PeriodPager<Content: View>: View {
    let state: AppState
    /// The page for the period `offset` steps from the selected one, drawn at
    /// `size`. Called for -1, 0 and +1 while a drag is running, and for 0
    /// alone the rest of the time.
    @ViewBuilder let page: (_ offset: Int, _ size: CGSize) -> Content

    /// How far the strip has been pulled from where it rests.
    @State private var drag: CGFloat = 0
    /// Set once a drag has proved itself sideways, so a scroll of the list
    /// underneath never drags the page with it. Cleared when the finger lifts.
    @State private var isPaging = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let width = max(1, size.width)
            #if os(iOS)
            HStack(spacing: 0) {
                neighbour(-1, size: size)
                page(0, size).frame(width: width)
                neighbour(1, size: size)
            }
            .frame(width: width * 3, alignment: .leading)
            .offset(x: -width + drag)
            // The gaps between a grid's cells are part of the page, so a drag
            // that starts on one still counts; simultaneous, so the lists
            // inside the page still scroll.
            .contentShape(Rectangle())
            .simultaneousGesture(pageDrag(width: width))
            #else
            page(0, size)
            #endif
        }
        .clipped()
    }

    #if os(iOS)
    /// The periods either side, built only while a drag is running: a year's
    /// page is hundreds of rows, and there is no reason to hold two more of
    /// them the whole time the page is just being read.
    @ViewBuilder
    private func neighbour(_ offset: Int, size: CGSize) -> some View {
        if isPaging, offset < 0 || state.canStepSelectedPeriodForward {
            page(offset, size).frame(width: size.width)
        } else {
            Color.clear.frame(width: size.width)
        }
    }

    private func pageDrag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: SwipeNavigation.minimumDistance)
            .onChanged { value in
                guard state.activePanel == nil, state.pendingReflection == nil else { return }
                if !isPaging {
                    // Until the drag is clearly sideways it belongs to
                    // whatever is scrolling underneath.
                    guard SwipeNavigation.isSideways(value.translation) else { return }
                    isPaging = true
                }
                drag = pull(value.translation.width, width: width)
            }
            .onEnded { value in
                guard isPaging else { return }
                isPaging = false
                let delta = SwipeNavigation.step(translation: value.translation,
                                                 predictedEnd: value.predictedEndTranslation)
                if let delta, delta < 0 || state.canStepSelectedPeriodForward {
                    settle(delta, width: width)
                } else {
                    // Not far enough, or nothing to bring in: back where it
                    // started.
                    withAnimation(PeriodPager.settleAnimation) { drag = 0 }
                }
            }
    }

    /// How far the strip actually moves for a drag of `dx`. Dragging back
    /// towards the present when there is nothing past it has nothing to bring
    /// in, so the page gives a little and no more — the resistance says the
    /// end has been reached without refusing the gesture outright.
    private func pull(_ dx: CGFloat, width: CGFloat) -> CGFloat {
        if dx < 0, !state.canStepSelectedPeriodForward {
            return max(dx / 4, -width / 8)
        }
        return max(-width, min(width, dx))
    }

    /// Carries the period the finger chose the rest of the way in. The step
    /// is taken first, without animation: the page that was beside us becomes
    /// the one we're on, and the strip is shifted by a page in the same
    /// breath so nothing moves on screen. What's left is the distance the
    /// finger didn't cover, which is what animates.
    private func settle(_ delta: Int, width: CGFloat) {
        var immediate = Transaction()
        immediate.disablesAnimations = true
        var stepped = false
        withTransaction(immediate) {
            stepped = state.stepSelectedPeriod(by: delta)
            if stepped {
                drag += CGFloat(delta) * width
            }
        }
        if stepped {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        withAnimation(PeriodPager.settleAnimation) { drag = 0 }
    }

    /// Short enough that the page has landed by the time the finger is off
    /// it, eased out so it arrives rather than stops.
    static var settleAnimation: Animation { .easeOut(duration: 0.25) }
    #endif
}
