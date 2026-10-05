import XCTest
@testable import Cadence

/// "Eat" and "Lunch" are the same thing.
final class MealTypeTests: XCTestCase {
    private func makeState(eatName: String = "Eat") -> AppState {
        UserDefaults.standard.removeObject(forKey: "cadence.activeSession")
        let types = SessionTypeStore(persisted: false)
        types.addType()
        if var eat = types.orderedTypes.last {
            eat.name = eatName
            types.update(eat)
        }
        let preferences = PreferencesStore(persisted: false)
        preferences.hasCompletedOnboarding = true
        preferences.workdayWeekdaysOnly = false
        preferences.workdayStartMinute = 0
        preferences.workdayEndMinute = 24 * 60 - 5
        return AppState(statsStore: StatsStore(persisted: false),
                        habitStore: HabitStore(persisted: false),
                        sleepStore: SleepStore(persisted: false),
                        sessionTypeStore: types,
                        preferences: preferences,
                        dayContextStore: DayContextStore(persisted: false),
                        pilotLog: PilotLog(fileURL: nil),
                        dayTemplateStore: DayTemplateStore(persisted: false))
    }

    private func eatId(_ state: AppState) -> String? {
        state.sessionTypeStore.orderedTypes.first { $0.name == "Eat" }?.id
    }

    func testLunchRunsAsEat() throws {
        let state = makeState()
        let eat = try XCTUnwrap(eatId(state))
        XCTAssertEqual(state.mealTypeId, eat)
        XCTAssertEqual(state.sessionType(for: .meal)?.id, eat)
        XCTAssertEqual(state.template(for: .home).anchors.first { $0.id == "lunch" }?.typeId, eat)
        XCTAssertEqual(state.template(for: .office).anchors.first { $0.id == "lunch" }?.typeId, eat)
    }

    /// Eating counts as lunch: once it's logged, lunch is off the plan.
    func testAnEatSessionIsLunch() throws {
        let state = makeState()
        let eat = try XCTUnwrap(eatId(state))
        state.dayContextStore.markStarted(.home, isUnusual: false, at: Date(), for: DayRows.key(for: Date()))
        state.refreshPlan()
        XCTAssertNotNil(state.todayPlan?.blocks.first { $0.id == "anchor-lunch" })

        state.selectedTypeId = eat
        state.selectPreset(30)
        state.startSession()
        XCTAssertNil(state.todayPlan?.blocks.first { $0.id == "anchor-lunch" })
    }

    func testWithoutAMealTypeLunchStaysOnNeeds() {
        let state = makeState(eatName: "Reading")
        XCTAssertEqual(state.mealTypeId, "needs")
        XCTAssertEqual(state.template(for: .home).anchors.first { $0.id == "lunch" }?.typeId, "needs")
    }
}
