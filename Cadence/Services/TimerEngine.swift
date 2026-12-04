import Foundation

@Observable
final class TimerEngine {
    private(set) var remaining: TimeInterval = 0
    private(set) var isRunning = false
    private(set) var isPaused = false

    private var targetEndDate: Date?
    private var timer: Timer?
    private var pausedRemaining: TimeInterval = 0
    var onTick: ((TimeInterval) -> Void)?
    var onComplete: (() -> Void)?

    func start(duration: TimeInterval) {
        stop()
        targetEndDate = Date().addingTimeInterval(duration)
        remaining = duration
        isRunning = true
        scheduleTimer()
    }

    func start(until endDate: Date) {
        stop()
        targetEndDate = endDate
        remaining = max(0, endDate.timeIntervalSince(Date()))
        isRunning = true
        scheduleTimer()
    }

    func pause() {
        guard isRunning, !isPaused else { return }
        timer?.invalidate()
        timer = nil
        pausedRemaining = remaining
        isPaused = true
    }

    func resume() {
        guard isPaused, pausedRemaining > 0 else { return }
        isPaused = false
        targetEndDate = Date().addingTimeInterval(pausedRemaining)
        scheduleTimer()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        isPaused = false
        targetEndDate = nil
        remaining = 0
        pausedRemaining = 0
    }

    private func scheduleTimer() {
        timer = Timer(timeInterval: Constants.Timer.tickInterval, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func tick() {
        guard let targetEndDate else {
            stop()
            return
        }

        let left = max(0, targetEndDate.timeIntervalSince(Date()))
        // The clock shows whole seconds, so only a new second is published:
        // every view that follows the timer redraws once a second, not on
        // each of the four checks that keep it landing on time.
        if left <= 0 || left.rounded(.up) != remaining.rounded(.up) {
            remaining = left
            onTick?(remaining)
        }

        if left <= 0 {
            let completionHandler = onComplete
            stop()
            completionHandler?()
        }
    }
}
