import Foundation

/// Drives the sit/stand clock for the running session.
///
/// All the arithmetic lives in `PostureState`, which is a pure function of the
/// stored anchors and `Date()`. This class only advances that state and mirrors
/// it into observable properties for the views — which is what lets the same
/// clock be saved, restored, and shared with another device without any device
/// counting from its own zero.
@Observable
final class SitStandManager {
    private(set) var currentPhase: PosturePhase = .sit
    private(set) var isActive = false
    private(set) var totalSittingSeconds: TimeInterval = 0
    private(set) var totalStandingSeconds: TimeInterval = 0
    private(set) var shouldPromptSwitch = false
    private(set) var currentPhaseElapsed: TimeInterval = 0

    /// The source of truth. The properties above are recomputed from it.
    private var state = PostureState.fresh()

    /// This device's configured ratio, asserted onto the clock at launch and
    /// whenever the setting changes. The clock carries a copy so a device
    /// adopting a running session mid-phase reads the same boundary; between
    /// sessions, each device's own setting wins.
    private(set) var limits: PostureLimits = .standard

    /// The shareable snapshot of the clock.
    var snapshot: PostureState { state }

    var phaseRemaining: TimeInterval {
        max(0, state.phaseLimit - currentPhaseElapsed)
    }

    /// Fires when the user should be prompted to switch posture
    var onPromptSwitch: ((PosturePhase) -> Void)?

    /// Fires when the state changed in a way worth saving and publishing. Not
    /// called on an ordinary tick: a tick only re-reads the clock from anchors
    /// the other devices already have, so there is nothing new to send.
    var onChange: (() -> Void)?

    /// Applies the configured sit/stand ratio. Safe to call mid-phase: the
    /// elapsed time stays where it is and only the boundary moves, so
    /// shortening a phase you have already sat through prompts at once
    /// rather than silently skipping the prompt.
    func setLimits(_ newLimits: PostureLimits) {
        guard newLimits != limits || newLimits != state.limits else { return }
        limits = newLimits
        state.limits = newLimits
        // Re-arm: a longer phase has room to prompt again, a shorter one may
        // already be past its new boundary.
        state.promptFired = state.phaseElapsed() >= state.phaseLimit && state.promptFired
        shouldPromptSwitch = false
        publish()
        onChange?()
    }

    func start() {
        ensureDay()
        beginRun()
    }

    func pause() {
        guard isActive else { return }
        state.bank()
        isActive = false
        shouldPromptSwitch = false
        publish()
        onChange?()
    }

    func resume() {
        ensureDay()
        beginRun()
    }

    func stop() -> TimeInterval {
        state.bank()
        isActive = false
        shouldPromptSwitch = false
        // A prompt still unanswered when the session ends goes with it, but
        // the question stands: re-arm it, so the next session asks again
        // instead of the phase staying "already asked" for the rest of the day.
        state.promptFired = false
        // Preserve phase, elapsed, and the running totals for the next session;
        // this is one continuous daily timer, not per-session.
        publish()
        onChange?()
        return state.standingBefore
    }

    /// Standing time accrued since the last call, advancing the marker. Lets
    /// each focus/meeting-focus session record only its own standing increment
    /// while the displayed totals stay shared and continuous. The marker is
    /// part of the shared state, so the other device won't log it twice.
    func consumeStandingForRecord() -> TimeInterval {
        let standing = state.standing()
        let delta = max(0, standing - state.recordedStanding)
        state.recordedStanding = standing
        onChange?()
        return delta
    }

    func toggle() {
        guard isActive else { return }
        state.bank()
        state.phase = state.phase.next
        state.carryOver = 0
        state.anchor = Date()
        state.promptFired = false
        shouldPromptSwitch = false
        publish()
        onChange?()
    }

    func dismissPrompt() {
        // Re-prompt in 10 minutes by rewinding the phase clock rather than
        // clearing it, so the day's sit/stand totals stay truthful.
        state.bank()
        let snoozeInterval: TimeInterval = 10 * 60
        state.carryOver = max(0, state.phaseLimit - snoozeInterval)
        state.anchor = isActive ? Date() : nil
        state.promptFired = false
        shouldPromptSwitch = false
        publish()
        onChange?()
    }

    func tick() {
        guard isActive, state.anchor != nil else { return }
        publish()

        guard !state.promptFired, currentPhaseElapsed >= state.phaseLimit else { return }
        state.promptFired = true
        shouldPromptSwitch = true
        onPromptSwitch?(state.phase.next)
        // Publish the fired flag: a device that adopts this session later
        // shouldn't re-prompt for a phase the user has already been asked about.
        onChange?()
    }

    /// Adopts a clock restored from disk or arriving from another device.
    ///
    /// The anchor is taken as given rather than reset to now — if it is set,
    /// some device believes the clock is running, and re-anchoring here is
    /// exactly the bug this state exists to fix. `isActive` is untouched: that
    /// belongs to the session lifecycle, not to the clock.
    func apply(_ incoming: PostureState) {
        guard Calendar.current.isDateInToday(incoming.day) else { return }
        state = incoming
        limits = incoming.limits
        shouldPromptSwitch = false
        publish()
    }

    /// Marks the clock as running, keeping any anchor already in flight — a
    /// session adopted from another device arrives mid-phase, and a fresh
    /// anchor would restart its phase at zero.
    private func beginRun() {
        isActive = true
        if state.anchor == nil { state.anchor = Date() }
        shouldPromptSwitch = false
        // Keep a prompt another device is showing for this phase; but being
        // past the limit isn't the same as having been asked — a phase
        // already over its limit prompts on the first tick.
        state.promptFired = state.promptFired && state.phaseElapsed() >= state.phaseLimit
        publish()
        onChange?()
    }

    /// Resets the clock if the calendar day has changed
    private func ensureDay() {
        guard !Calendar.current.isDateInToday(state.day) else { return }
        state = .fresh(limits: limits)
        publish()
    }

    /// Mirrors the state into the observable properties the views read.
    private func publish() {
        let now = Date()
        // Only on a change: every view reading the phase would otherwise
        // redraw on each tick of the session clock.
        if currentPhase != state.phase { currentPhase = state.phase }
        currentPhaseElapsed = state.phaseElapsed(at: now)
        totalSittingSeconds = state.sitting(at: now)
        totalStandingSeconds = state.standing(at: now)
    }
}
