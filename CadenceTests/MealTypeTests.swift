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
        // Before lunch, so there's a lunch on the plan to take off it.
        pinLocalHour(9)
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

    /// A fresh install ships Eat, and the shipped plans' Lunch runs as it.
    func testAFreshInstallsLunchRunsAsTheShippedEat() {
        let state = makeState(eatName: "Reading")
        XCTAssertEqual(state.mealTypeId, "eat")
        XCTAssertEqual(state.template(for: .home).anchors.first { $0.id == "lunch" }?.typeId, "eat")
    }

    /// An install from before Eat shipped has Needs instead, and the shipped
    /// plans' Lunch lands on it rather than on a type it doesn't have.
    func testAnOlderInstallsLunchRunsAsNeeds() throws {
        struct Payload: Encodable {
            var version = 2
            var types: [String: Mergeable<SessionTypeConfig>]
        }
        let state = makeState(eatName: "Reading")
        let needs = SessionTypeConfig(id: "needs", name: "Needs", icon: "face.smiling",
                                      colorName: .green, mode: .break, sortOrder: 4)
        state.sessionTypeStore.merge(remoteData: try JSONEncoder().encode(Payload(types: ["needs": Mergeable(needs)])))
        state.sessionTypeStore.delete(id: "eat")

        XCTAssertEqual(state.mealTypeId, "needs")
        XCTAssertEqual(state.template(for: .home).anchors.first { $0.id == "lunch" }?.typeId, "needs")
    }
}
