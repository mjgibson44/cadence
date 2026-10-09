import Foundation

/// What the Siri and Shortcuts actions do, kept here rather than in the
/// intents so it can be tested like the rest of the app: each one is the
/// same thing a button already does, reached without the screen.
extension AppState {

    // MARK: - Entries

    /// Files a standalone entry, the same as Save on a fresh entry form.
    /// Nothing to say files nothing.
    @discardableResult
    func addEntry(_ text: String, at date: Date = Date()) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        statsStore.recordNote(SessionReflection(notes: trimmed), at: date)
        syncService.push()
        return true
    }

    // MARK: - Sleep

    /// Sets the bed and/or wake time on the night that ends on `morning`,
    /// leaving whichever isn't given as it was. Only the clock time of each is
    /// read — Siri hands over "11pm" on whatever day it likes — and it lands
    /// on the same quarter hours the sleep sheet's cells do.
    @discardableResult
    func logSleep(bedtime: Date?, wake: Date?, morning: Date = Date()) -> SleepEntry {
        let key = DayRows.key(for: morning)
        var entry = sleepStore.entry(for: key)
            ?? SleepEntry(dateKey: key, bedMinutes: nil, wakeMinutes: nil)
        if let bedtime {
            entry.bedMinutes = SleepEntry.minutes(
                clock: TimeFormatting.minutesFromMidnight(of: bedtime), in: SleepEntry.nightWindow)
        }
        if let wake {
            entry.wakeMinutes = SleepEntry.minutes(
                clock: TimeFormatting.minutesFromMidnight(of: wake), in: SleepEntry.morningWindow)
        }
        sleepStore.setEntry(entry)
        return entry
    }

    /// "Going to bed": now, as the bedtime of the night ahead. Past noon that
    /// night ends tomorrow morning; after midnight it ends this one.
    @discardableResult
    func noteBedtime(at now: Date = Date()) -> SleepEntry {
        let calendar = Calendar.current
        let morning = TimeFormatting.minutesFromMidnight(of: now) >= 12 * 60
            ? calendar.date(byAdding: .day, value: 1, to: now) ?? now
            : now
        return logSleep(bedtime: now, wake: nil, morning: morning)
    }

    /// "I'm up": now, as this morning's wake time.
    @discardableResult
    func noteWake(at now: Date = Date()) -> SleepEntry {
        logSleep(bedtime: nil, wake: now, morning: now)
    }

    // MARK: - Habits

    /// Ticks or unticks a habit, as the Habit page's checkbox does.
    func setHabit(_ habitId: String, done: Bool, on date: Date = Date()) {
        habitStore.setCompleted(done, habitId: habitId, on: DayRows.key(for: date))
    }

    // MARK: - Sessions

    /// The length a session started without one runs for: whatever the New
    /// Session panel last had picked, or its usual 45 minutes.
    var defaultSessionMinutes: Int { durationMinutes ?? 45 }

    /// Starts a session as the New Session panel would with this type and
    /// length picked — recording whatever was running first, as a switch
    /// does. False when the type is gone or the length is nothing.
    @discardableResult
    func startSession(typeId: String, minutes: Int) -> Bool {
        guard minutes > 0, sessionTypeStore.config(for: typeId) != nil else { return false }
        selectedTypeId = typeId
        selectPreset(minutes)
        startSession()
        return activeSession?.typeId == typeId
    }
}
