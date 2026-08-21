import Foundation

enum Constants {
    enum Duration {
        static let sessionPresets: [Int] = [5, 10, 15, 30, 45, 60]
        static let nextEventBuffer: TimeInterval = 2 * 60 // 2 minutes
        static let minimumSitStandSession: TimeInterval = 30 * 60 // 30 minutes
    }

    enum Timer {
        static let tickInterval: TimeInterval = 0.25
    }

    enum SitStand {
        static let sitDuration: TimeInterval = 50 * 60  // 50 minutes
        static let standDuration: TimeInterval = 10 * 60 // 10 minutes
    }

    enum Notification {
        static let sessionCompleteID = "cadence.session.complete"
        static let postureSwitch = "cadence.posture.switch"
        static let meetingWarningID = "cadence.meeting.warning"
        static let meetingWarningLeadTime: TimeInterval = 5 * 60 // 5 minutes
    }

    enum UI {
        static let mainContentWidth: CGFloat = 380
        /// Max width for the middle column so its content (headers + body)
        /// stays legible and centered instead of stretching on wide windows.
        /// = mainContentWidth + the 40pt horizontal padding each side.
        static let mainColumnMaxWidth: CGFloat = 460
        static let statsColumnWidth: CGFloat = 340
        static let leftPanelWidth: CGFloat = 340
        static let totalWidth: CGFloat = 720
        static let totalWidthWithLeftPanel: CGFloat = totalWidth + leftPanelWidth
        static let popoverMinHeight: CGFloat = 600
        static let durationButtonHeight: CGFloat = 36
        static let countdownFontSize: CGFloat = 56
        static let radialClockMinWidth: CGFloat = 380
        static let radialClockMinHeight: CGFloat = 600
        static let radialClockDefaultSize: CGFloat = 760
        /// Below this width the clock switches to the stacked "mobile" layout
        /// (clock on top, session/event details beneath). Also what an eventual
        /// iOS build would use for phone-width screens.
        static let compactLayoutWidth: CGFloat = 560
    }

    enum Stats {
        static let userDefaultsKey = "cadence.dailyStats"
        static let allDaysKey = "cadence.allDailyStats"
    }

    enum Goals {
        static let focusMinutes: Int = 300        // 5 hours
        static let totalBreakMinutes: Int = 50
        static let sitStandRatio: Double = 5.0    // 5:1 sit:stand
    }

    enum Day {
        static let defaultWorkdayStartMinutes: Int = 9 * 60   // 9:00 AM
        static let defaultWorkdayEndMinutes: Int = 18 * 60    // 6:00 PM
        static let defaultWakeMinutes: Int = 7 * 60           // 7:00 AM
        static let defaultSleepMinutes: Int = 22 * 60         // 10:00 PM
    }

    enum Suggestions {
        static let focusBlockMinutes: Int = 50    // matches sit duration
        static let breakMinutes: Int = 10
        static let lunchDurationMinutes: Int = 60
        /// Lunch is only suggested inside this window (minutes from midnight):
        /// "close to noon" through the end of the 12–1 hour.
        static let lunchWindowStartMinutes: Int = 11 * 60 + 30
        static let lunchWindowEndMinutes: Int = 13 * 60
    }
}
