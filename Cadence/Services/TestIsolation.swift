import Foundation
import ObjectiveC

/// Keeps a test run out of the real app's data.
///
/// The tests run inside the app itself, and on the Mac a sandboxed app's
/// settings and files live in one container per bundle id — the same one the
/// copy of Lantern in /Applications uses. So a test run read and wrote the
/// real settings while the real app was open: tests that set and cleared the
/// running session's key cleared the user's running session with it.
///
/// Under tests, then, `UserDefaults.standard` is a suite of its own, emptied
/// at the start of every run, and the app's own state keeps its stores in
/// memory (`CadenceApp`). Nothing here runs outside a test.
enum TestIsolation {
    static let suiteName = "com.mjgibson44.cadence.under-test"

    /// The suite standing in for `.standard`, once swapped in.
    fileprivate static var defaults: UserDefaults?

    /// Points `UserDefaults.standard` at the test suite, for the rest of the
    /// process. Call before anything reads a setting.
    static func isolateDefaults() {
        guard SyncService.isRunningTests, defaults == nil,
              let suite = UserDefaults(suiteName: suiteName),
              let original = class_getClassMethod(UserDefaults.self, #selector(getter: UserDefaults.standard)),
              let replacement = class_getClassMethod(IsolatedDefaults.self,
                                                     #selector(IsolatedDefaults.isolatedStandard))
        else { return }
        suite.removePersistentDomain(forName: suiteName)
        defaults = suite
        method_exchangeImplementations(original, replacement)
    }
}

/// Holds the stand-in for `+[NSUserDefaults standardUserDefaults]`.
private final class IsolatedDefaults: NSObject {
    @objc class func isolatedStandard() -> UserDefaults {
        TestIsolation.defaults ?? UserDefaults(suiteName: TestIsolation.suiteName)!
    }
}
