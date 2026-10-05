#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum Constants {
    enum Duration {
        static let sessionPresets: [Int] = [5, 10, 15, 20, 25, 30, 45, 60, 90, 120]
        static let nextEventBuffer: TimeInterval = 2 * 60 // 2 minutes
    }

    enum Timer {
        static let tickInterval: TimeInterval = 0.25
    }

    /// The shipped sit/stand ratio. Settings can change it — see
    /// `PreferencesStore`, which starts from these — so nothing that runs the
    /// clock should read them directly; `PostureState.limits` is the live one.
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
        static let defaultWindowWidth: CGFloat = 480
        static let defaultWindowHeight: CGFloat = 940
        static let minWindowWidth: CGFloat = 420
        static let minWindowHeight: CGFloat = 700
        /// Max width the mode content stretches to on wide windows.
        static let contentMaxWidth: CGFloat = 560
    }

    enum Stats {
        static let userDefaultsKey = "cadence.dailyStats"
        static let allDaysKey = "cadence.allDailyStats"
    }

    /// The shipped lengths for a recommended block, also settable — the
    /// suggestion engine reads `PreferencesStore`, not these.
    enum Suggestions {
        static let focusBlockMinutes: Int = 50    // matches sit duration
        /// A few minutes of nothing between focus blocks.
        static let breakMinutes: Int = 5
    }
}

extension Constants {
    /// "App came to the foreground", spelled per platform.
    static var becameActiveNotification: Foundation.Notification.Name {
        #if os(macOS)
        NSApplication.didBecomeActiveNotification
        #else
        UIApplication.didBecomeActiveNotification
        #endif
    }
}
