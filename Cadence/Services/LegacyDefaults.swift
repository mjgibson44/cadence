import Foundation

/// One-time rescue of settings written under the app's previous bundle
/// identifier.
///
/// `UserDefaults.standard` is keyed by bundle ID, so renaming the app's
/// identifier silently orphans everything stored there — for Cadence that's
/// the custom session types, blocked websites and calendar selection, none of
/// which have a file on disk to fall back to. (Habits, sleep and stats are
/// also written to Application Support, so those survive on their own.)
enum LegacyDefaults {
    /// The identifier used before the App ID `com.cadence.app` turned out to
    /// be registered to another developer.
    static let previousBundleID = "com.cadence.app"
    private static let migratedKey = "cadence.migratedFromLegacyDomain"

    /// Copies any `cadence.*` settings from the old domain that the current
    /// one is missing. Safe to call on every launch: it no-ops once done, and
    /// never overwrites a value this build has already written.
    static func migrateIfNeeded(into defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: migratedKey) else { return }
        guard Bundle.main.bundleIdentifier != previousBundleID,
              let legacy = UserDefaults(suiteName: previousBundleID) else {
            defaults.set(true, forKey: migratedKey)
            return
        }

        for (key, value) in legacy.dictionaryRepresentation()
        where key.hasPrefix("cadence.") || key == "appearanceMode" {
            if defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: migratedKey)
    }
}
