import XCTest
@testable import Cadence

/// What "Suggest what to do next" offers with nothing set up: focus, then a
/// break, the break types taking turns, and never a meal.
final class SuggestionTests: XCTestCase {
    private func makeState() -> AppState {
        UserDefaults.standard.removeObject(forKey: "cadence.activeSession")
        let preferences = PreferencesStore(persisted: false)
        preferences.hasCompletedOnboarding = true
        preferences.suggestionsEnabled = true
        preferences.suggestionsFollowCalendar = false
        return AppState(statsStore: StatsStore(persisted: false),
                        habitStore: HabitStore(persisted: false),
                        sleepStore: SleepStore(persisted: false),
                        sessionTypeStore: SessionTypeStore(persisted: false),
                        preferences: preferences,
                        dayContextStore: DayContextStore(persisted: false),
                        pilotLog: PilotLog(fileURL: nil),
                        dayTemplateStore: DayTemplateStore(persisted: false))
    }

    /// Logs sessions back to back, the last ending a minute ago.
    private func log(_ typeIds: [String], in state: AppState) {
        var start = Date().addingTimeInterval(-Double(typeIds.count) * 20 * 60 - 60)
        for typeId in typeIds {
            if state.sessionTypeStore.config(for: typeId)?.mode == .focus {
                state.statsStore.recordFocusSession(durationSeconds: 20 * 60, standingSeconds: 0,
                                                    typeId: typeId, startDate: start)
            } else {
                state.statsStore.recordBreakSession(durationSeconds: 20 * 60, typeId: typeId,
                                                    startDate: start)
            }
            start.addTimeInterval(20 * 60)
        }
    }

    func testTheDefaultsAreFocusMeetingBreakMoveAndEat() {
        XCTAssertEqual(SessionTypeConfig.defaultTypes.map(\.id), ["focus", "meeting", "break", "move", "eat"])
    }

    func testAFreshDayStartsWithFocusAtTheFocusBlockLength() throws {
        let state = makeState()
        let suggestion = try XCTUnwrap(state.suggestedNextSession())
        XCTAssertEqual(suggestion.config.id, "focus")
        XCTAssertEqual(suggestion.minutes, state.preferences.focusBlockMinutes)
    }

    func testTheBreakTypesTakeTurns() throws {
        let state = makeState()
        log(["focus"], in: state)
        XCTAssertEqual(try XCTUnwrap(state.suggestedNextSession()).config.id, "break")
        XCTAssertEqual(state.suggestedNextSession()?.minutes, state.preferences.breakBlockMinutes)

        log(["break", "focus"], in: state)
        XCTAssertEqual(try XCTUnwrap(state.suggestedNextSession()).config.id, "move")

        log(["move", "focus"], in: state)
        XCTAssertEqual(try XCTUnwrap(state.suggestedNextSession()).config.id, "break")
    }

    func testComingOffABreakSuggestsFocus() throws {
        let state = makeState()
        log(["focus", "move"], in: state)
        XCTAssertEqual(try XCTUnwrap(state.suggestedNextSession()).config.id, "focus")
    }

    /// Eat has had the least of today all day, and still isn't offered.
    func testAMealIsNeverOfferedAsABreak() throws {
        let state = makeState()
        log(["focus", "break", "focus", "move", "focus"], in: state)
        XCTAssertNotEqual(try XCTUnwrap(state.suggestedNextSession()).config.id, "eat")
    }
}
