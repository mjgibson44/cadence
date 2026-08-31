import XCTest
@testable import Cadence

/// Meals: filed as standalone entries like written ones, told apart by the
/// food log hanging off their reflection.
@MainActor
final class FoodEntryTests: XCTestCase {

    private func makeState() -> AppState {
        AppState(statsStore: StatsStore(persisted: false),
                 habitStore: HabitStore(persisted: false),
                 sleepStore: SleepStore(persisted: false),
                 sessionTypeStore: SessionTypeStore(persisted: false))
    }

    private func sampleMeal() -> SessionReflection {
        SessionReflection(
            notes: "Rice bowl",
            food: FoodLog(meal: "Lunch", ingredients: ["Tofu", "Broccoli"],
                          before: ["Hungry"], after: ["Tired"])
        )
    }

    // MARK: - Model

    /// A reflection saved before meals existed has no `food` key at all, and
    /// must still decode — a throw here takes the whole day's log with it.
    func testReflectionWithoutFoodKeyStillDecodes() throws {
        let json = #"{"feelings":["Tired"],"health":[],"notes":"hi"}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(SessionReflection.self, from: json)
        XCTAssertNil(decoded.food)
        XCTAssertEqual(decoded.feelings, ["Tired"])
    }

    func testFoodLogSurvivesARoundTrip() throws {
        let data = try JSONEncoder().encode(sampleMeal())
        let decoded = try JSONDecoder().decode(SessionReflection.self, from: data)
        XCTAssertEqual(decoded.food, sampleMeal().food)
    }

    func testFoodLogToleratesMissingKeys() throws {
        let json = #"{"ingredients":["Eggs"]}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(FoodLog.self, from: json)
        XCTAssertEqual(decoded.ingredients, ["Eggs"])
        XCTAssertTrue(decoded.before.isEmpty)
        XCTAssertTrue(decoded.after.isEmpty)
    }

    /// A meal form opened and closed without picking anything is nothing to
    /// file — otherwise the list gains a timestamp with no meal in it.
    func testAnUntouchedMealIsEmpty() {
        XCTAssertTrue(SessionReflection(food: FoodLog()).isEmpty)
        XCTAssertFalse(SessionReflection(food: FoodLog(meal: "Snack")).isEmpty)
        XCTAssertFalse(SessionReflection(food: FoodLog(ingredients: ["Tofu"])).isEmpty)
        XCTAssertFalse(SessionReflection(notes: "just a note", food: FoodLog()).isEmpty)
    }

    /// The list is the canonical save order, so it has to stay predictable:
    /// alphabetical, with no food listed twice.
    func testIngredientOptionsAreAlphabeticalAndUnique() {
        let all = FoodLog.ingredientOptions
        XCTAssertEqual(all, all.sorted())
        XCTAssertEqual(all.count, Set(all).count)
    }

    // MARK: - Filing

    func testSavingAMealFilesItAmongTheDaysEntries() {
        let state = makeState()
        state.beginNewEntry(kind: .food)
        XCTAssertEqual(state.pendingReflection?.kind, .food)

        state.saveReflection(sampleMeal())

        let log = state.statsStore.today.sessionLog
        XCTAssertEqual(log.count, 1)
        let entry = try! XCTUnwrap(log.first)
        XCTAssertTrue(entry.isFood)
        XCTAssertTrue(entry.isNote)
        XCTAssertEqual(entry.reflection?.food?.meal, "Lunch")
        XCTAssertEqual(entry.reflection?.food?.ingredients, ["Tofu", "Broccoli"])
        // It is not a session, so nothing that counts time may move.
        XCTAssertEqual(entry.durationSeconds, 0)
        XCTAssertEqual(state.statsStore.today.totalSessions, 0)
    }

    /// A meal written up after the fact files at the time it was eaten, so it
    /// sorts into its real place in the day.
    func testABackdatedMealFilesAtItsOwnTime() {
        let state = makeState()
        state.beginNewEntry(kind: .food)
        let earlier = Date().addingTimeInterval(-3 * 3600)
        state.saveReflection(sampleMeal(), at: earlier)

        let entry = try! XCTUnwrap(state.statsStore.today.sessionLog.first)
        XCTAssertEqual(entry.startDate.timeIntervalSince1970,
                       earlier.timeIntervalSince1970, accuracy: 0.5)
    }

    func testAnEmptyMealFilesNothing() {
        let state = makeState()
        state.beginNewEntry(kind: .food)
        state.saveReflection(SessionReflection(food: FoodLog()))
        XCTAssertTrue(state.statsStore.today.sessionLog.isEmpty)
    }

    /// Reopening from a summary row has to bring back the form the entry was
    /// written on; the meal's questions aren't on the regular one.
    func testAMealReopensOnTheMealForm() {
        let state = makeState()
        state.beginNewEntry(kind: .food)
        state.saveReflection(sampleMeal())
        let entry = try! XCTUnwrap(state.statsStore.today.sessionLog.first)

        state.editReflection(for: entry)
        XCTAssertEqual(state.pendingReflection?.kind, .food)
        XCTAssertEqual(state.pendingReflection?.initialReflection?.food?.before, ["Hungry"])
    }

    func testAWrittenEntryReopensOnTheRegularForm() {
        let state = makeState()
        state.beginNewEntry()
        XCTAssertEqual(state.pendingReflection?.kind, .regular)
        state.saveReflection(SessionReflection(mood: .great, notes: "Filed a thought"))
        let entry = try! XCTUnwrap(state.statsStore.today.sessionLog.first)

        XCTAssertFalse(entry.isFood)
        state.editReflection(for: entry)
        XCTAssertEqual(state.pendingReflection?.kind, .regular)
    }
}
