import Foundation

@Observable
final class SitStandManager {
    private(set) var currentPhase: PosturePhase = .sit
    private(set) var isActive = false
    private(set) var totalSittingSeconds: TimeInterval = 0
    private(set) var totalStandingSeconds: TimeInterval = 0
    private(set) var shouldPromptSwitch = false
    private(set) var currentPhaseElapsed: TimeInterval = 0

    private var phaseStartDate: Date?
    private var sittingAccumulated: TimeInterval = 0
    private var standingAccumulated: TimeInterval = 0
    private var promptFiredForCurrentPhase = false

    /// Accumulated phase time carried over between sessions
    private var carryOverPhaseElapsed: TimeInterval = 0

    /// Standing seconds already written to stats. The running totals below are a
    /// single shared timer across every sit/stand session (focus + meeting
    /// focus), so each session records only its own increment.
    private var lastRecordedStandingSeconds: TimeInterval = 0

    /// Tracks which calendar day the carry-over state belongs to
    private var lastActiveDate: Date = Date()

    var phaseRemaining: TimeInterval {
        let limit = currentPhase == .sit ? Constants.SitStand.sitDuration : Constants.SitStand.standDuration
        return max(0, limit - currentPhaseElapsed)
    }

    /// Fires when the user should be prompted to switch posture
    var onPromptSwitch: ((PosturePhase) -> Void)?

    func start() {
        ensureDay()
        isActive = true
        // Continue the shared daily timer — the sitting/standing totals and the
        // phase carry across sessions (reset only on a new day, in ensureDay()).
        currentPhaseElapsed = carryOverPhaseElapsed
        phaseStartDate = Date()
        shouldPromptSwitch = false
        // Only reset prompt flag if we haven't already exceeded the limit
        let limit = currentPhase == .sit ? Constants.SitStand.sitDuration : Constants.SitStand.standDuration
        promptFiredForCurrentPhase = carryOverPhaseElapsed >= limit
        lastActiveDate = Date()
    }

    func pause() {
        guard isActive else { return }
        finalizeCurrentPhase()
        isActive = false
        carryOverPhaseElapsed = currentPhaseElapsed
        phaseStartDate = nil
        shouldPromptSwitch = false
    }

    func resume() {
        ensureDay()
        isActive = true
        phaseStartDate = Date()
        shouldPromptSwitch = false
        let limit = currentPhase == .sit ? Constants.SitStand.sitDuration : Constants.SitStand.standDuration
        promptFiredForCurrentPhase = carryOverPhaseElapsed >= limit
    }

    func stop() -> TimeInterval {
        finalizeCurrentPhase()
        let standing = totalStandingSeconds
        isActive = false
        // Preserve phase, elapsed, and the running totals for the next session;
        // this is one continuous daily timer, not per-session.
        carryOverPhaseElapsed = currentPhaseElapsed
        phaseStartDate = nil
        shouldPromptSwitch = false
        return standing
    }

    /// Standing time accrued since the last call, advancing the marker. Lets
    /// each focus/meeting-focus session record only its own standing increment
    /// while the displayed totals stay shared and continuous.
    func consumeStandingForRecord() -> TimeInterval {
        let delta = max(0, totalStandingSeconds - lastRecordedStandingSeconds)
        lastRecordedStandingSeconds = totalStandingSeconds
        return delta
    }

    func toggle() {
        guard isActive else { return }
        finalizeCurrentPhase()
        currentPhase = currentPhase.next
        phaseStartDate = Date()
        carryOverPhaseElapsed = 0
        shouldPromptSwitch = false
        promptFiredForCurrentPhase = false
    }

    func dismissPrompt() {
        shouldPromptSwitch = false
        // Re-prompt in 10 minutes by resetting phase tracking
        let limit = currentPhase == .sit ? Constants.SitStand.sitDuration : Constants.SitStand.standDuration
        let snoozeInterval: TimeInterval = 10 * 60
        carryOverPhaseElapsed = limit - snoozeInterval
        phaseStartDate = Date()
        promptFiredForCurrentPhase = false
        // Finalize accumulated time so totals stay correct
        switch currentPhase {
        case .sit: sittingAccumulated = totalSittingSeconds
        case .stand: standingAccumulated = totalStandingSeconds
        }
    }

    func tick() {
        guard isActive, let phaseStartDate else { return }

        let elapsed = Date().timeIntervalSince(phaseStartDate)
        currentPhaseElapsed = carryOverPhaseElapsed + elapsed

        switch currentPhase {
        case .sit:
            totalSittingSeconds = sittingAccumulated + elapsed
            totalStandingSeconds = standingAccumulated

            let limit = Constants.SitStand.sitDuration
            if !promptFiredForCurrentPhase && currentPhaseElapsed >= limit {
                promptFiredForCurrentPhase = true
                shouldPromptSwitch = true
                onPromptSwitch?(.stand)
            }
        case .stand:
            totalStandingSeconds = standingAccumulated + elapsed
            totalSittingSeconds = sittingAccumulated

            let limit = Constants.SitStand.standDuration
            if !promptFiredForCurrentPhase && currentPhaseElapsed >= limit {
                promptFiredForCurrentPhase = true
                shouldPromptSwitch = true
                onPromptSwitch?(.sit)
            }
        }
    }

    /// Resets carry-over state if the calendar day has changed
    private func ensureDay() {
        if !Calendar.current.isDateInToday(lastActiveDate) {
            currentPhase = .sit
            carryOverPhaseElapsed = 0
            currentPhaseElapsed = 0
            promptFiredForCurrentPhase = false
            // New day resets the shared running totals.
            sittingAccumulated = 0
            standingAccumulated = 0
            totalSittingSeconds = 0
            totalStandingSeconds = 0
            lastRecordedStandingSeconds = 0
        }
    }

    private func finalizeCurrentPhase() {
        guard let phaseStartDate else { return }
        let elapsed = Date().timeIntervalSince(phaseStartDate)
        switch currentPhase {
        case .sit: sittingAccumulated += elapsed
        case .stand: standingAccumulated += elapsed
        }
    }
}
