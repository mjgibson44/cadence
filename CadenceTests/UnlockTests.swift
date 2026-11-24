import Security
import StoreKit
import StoreKitTest
import XCTest
@testable import Cadence

/// The unlock: what the free four weeks hold back, who is never asked to buy,
/// and the purchase itself, sold by StoreKitTest from `Lantern.storekit`.
final class UnlockTests: XCTestCase {

    // The paywall, switched on for what's tested here.
    override func setUp() {
        super.setUp()
        HistoryWindow.sellsUnlock = true
    }

    override func tearDown() {
        HistoryWindow.sellsUnlock = false
        super.tearDown()
    }

    private let calendar = Calendar.current
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 12, hour: 15))!

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
    }

    private func freshDefaults() -> UserDefaults {
        let name = "unlock-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    // MARK: - The window

    func testWindowIsTheLastFourteenDaysAsTrailingRowsCountsThem() {
        XCTAssertEqual(HistoryWindow.start(today: now), day(-13))
        XCTAssertEqual(HistoryWindow.start(today: now), TrailingRows.row(days: 14, today: now).start)
    }

    func testNothingLocksInTheFirstFortnight() {
        XCTAssertNil(HistoryWindow.lockedBefore(firstRecordedDay: day(-13), hasFullHistory: false, today: now))
        XCTAssertNil(HistoryWindow.lockedBefore(firstRecordedDay: nil, hasFullHistory: false, today: now))
    }

    func testOlderDaysLockOnceThereIsOlderHistory() {
        XCTAssertEqual(HistoryWindow.lockedBefore(firstRecordedDay: day(-14), hasFullHistory: false, today: now),
                       day(-13))
        XCTAssertNil(HistoryWindow.lockedBefore(firstRecordedDay: day(-300), hasFullHistory: true, today: now))
    }

    func testAFourWeekStretchKeepsItsLastFortnightOpen() {
        let period = TrailingRows.row(days: 28, today: now)
        XCTAssertEqual(period.lockedCount(before: day(-13)), 14)
        let open = period.opening(from: day(-13))
        XCTAssertEqual(open?.days.count, 14)
        XCTAssertEqual(open?.start, day(-13))
        XCTAssertEqual(open?.end, day(0))
        // Nothing locked: the stretch itself.
        XCTAssertEqual(period.opening(from: nil), period)
        XCTAssertEqual(period.lockedCount(before: nil), 0)
        // All of it before the window: nothing open.
        XCTAssertNil(TrailingRows.row(days: 7, today: day(-20)).opening(from: day(-13)))
    }

    func testSearchCountsLockedMatchesWithoutShowingThem() {
        func note(_ text: String, daysAgo: Int) -> DailyStats {
            var stats = DailyStats(date: DayRows.key(for: day(-daysAgo)))
            stats.sessionLog = [SessionEntry.note(reflection: SessionReflection(notes: text),
                                                  at: day(-daysAgo).addingTimeInterval(9 * 3600))]
            return stats
        }
        let days = [note("Sync bug again", daysAgo: 2), note("Sync bug first seen", daysAgo: 40)]
        let results = EntrySearch.results(query: "sync", days: days, sleepEntries: [:],
                                          kind: { DaySummary.kind(of: $0, types: SessionTypeStore(persisted: false)) }, lockedBefore: day(-13))
        XCTAssertEqual(results.hits.map(\.dayKey), [DayRows.key(for: day(-2))])
        XCTAssertEqual(results.locked, 1)
        let open = EntrySearch.results(query: "sync", days: days, sleepEntries: [:], kind: { DaySummary.kind(of: $0, types: SessionTypeStore(persisted: false)) })
        XCTAssertEqual(open.hits.count, 2)
        XCTAssertEqual(open.locked, 0)
    }

    // MARK: - Early users

    func testTestFlightAndLocalBuildsAreEarly() {
        for build: EarlyAccess.Build? in [.testFlight, .local, nil] {
            XCTAssertTrue(EarlyAccess.isEarly(build: build, flagged: false, firstRecordedDay: nil,
                                              firstDownload: nil), "\(String(describing: build))")
        }
    }

    func testAnAppStoreCustomerIsEarlyOnlyWithTheFlagOrOlderHistory() {
        XCTAssertFalse(EarlyAccess.isEarly(build: .appStore, flagged: false, firstRecordedDay: nil,
                                           firstDownload: day(-40)))
        XCTAssertTrue(EarlyAccess.isEarly(build: .appStore, flagged: true, firstRecordedDay: nil,
                                          firstDownload: day(-40)))
        // History from months before the download: a tester who moved over.
        XCTAssertTrue(EarlyAccess.isEarly(build: .appStore, flagged: false, firstRecordedDay: day(-200),
                                          firstDownload: day(-10)))
    }

    func testBackfillingTheFirstWeekDoesNotMakeANewCustomerEarly() {
        // Last night's sleep and the week's habits, logged on day one.
        XCTAssertFalse(EarlyAccess.isEarly(build: .appStore, flagged: false, firstRecordedDay: day(-17),
                                           firstDownload: day(-10)))
        XCTAssertTrue(EarlyAccess.isEarly(build: .appStore, flagged: false, firstRecordedDay: day(-18),
                                          firstDownload: day(-10)))
    }

    func testTheFlagIsKeptOnThisDevice() {
        let defaults = freshDefaults()
        UnlockStore(defaults: defaults, usesCloud: false, build: .testFlight).markEarly()
        let later = UnlockStore(defaults: defaults, usesCloud: false, build: .appStore, firstDownload: day(0))
        XCTAssertTrue(later.isFlaggedEarly)
        XCTAssertTrue(later.hasFullHistory(firstRecordedDay: nil))
    }

    // MARK: - Preview

    func testPreviewActsAsANewCustomerInATestBuildOnly() {
        let store = UnlockStore(defaults: freshDefaults(), usesCloud: false, build: .local)
        XCTAssertTrue(store.hasFullHistory(firstRecordedDay: day(-200)))
        store.previewsAsNewCustomer = true
        XCTAssertTrue(store.isPreviewing)
        XCTAssertFalse(store.hasFullHistory(firstRecordedDay: day(-200)))

        // Ignored in the App Store build: a customer can't turn it on and
        // can't be stuck with it.
        let shipped = UnlockStore(defaults: freshDefaults(), usesCloud: false, build: .appStore,
                                  firstDownload: day(-300))
        shipped.previewsAsNewCustomer = true
        XCTAssertFalse(shipped.canPreview)
        XCTAssertTrue(shipped.hasFullHistory(firstRecordedDay: day(-400)))
    }

    // MARK: - The pages

    func testOnlyPagesWhollyBeforeTheFortnightLockWhole() {
        let unlock = UnlockStore(defaults: freshDefaults(), usesCloud: false, build: .appStore,
                                 firstDownload: Date().addingTimeInterval(-90 * 86400))
        let habits = HabitStore(persisted: false)
        habits.add(name: "Read")
        let today = calendar.startOfDay(for: Date())
        let old = calendar.date(byAdding: .day, value: -80, to: today)!
        habits.setCompleted(true, habitId: habits.habits[0].id, on: DayRows.key(for: old))
        let state = AppState(statsStore: StatsStore(persisted: false), habitStore: habits,
                             sleepStore: SleepStore(persisted: false),
                             sessionTypeStore: SessionTypeStore(persisted: false),
                             preferences: PreferencesStore(persisted: false), unlockStore: unlock)

        XCTAssertFalse(state.hasFullHistory)
        XCTAssertEqual(state.historyLockedBefore(), HistoryWindow.start())
        // A day three weeks back is wholly locked; one ten days back isn't.
        XCTAssertTrue(state.isHistoryLocked(from: calendar.date(byAdding: .day, value: -21, to: today)!))
        XCTAssertFalse(state.isHistoryLocked(from: calendar.date(byAdding: .day, value: -10, to: today)!))
        // A stretch reaching into the week shows its open days.
        XCTAssertFalse(state.isHistoryLocked(from: calendar.date(byAdding: .day, value: -27, to: today)!,
                                             through: today))

        unlock.markEarly()
        XCTAssertNil(state.historyLockedBefore())
    }

    /// While the unlock isn't on sale, a new customer with months behind
    /// them sees every day of it.
    func testNothingLocksWhileTheUnlockIsNotSold() {
        HistoryWindow.sellsUnlock = false
        let unlock = UnlockStore(defaults: freshDefaults(), usesCloud: false, build: .appStore,
                                 firstDownload: Date().addingTimeInterval(-90 * 86400))
        let habits = HabitStore(persisted: false)
        habits.add(name: "Read")
        let old = calendar.date(byAdding: .day, value: -80, to: calendar.startOfDay(for: Date()))!
        habits.setCompleted(true, habitId: habits.habits[0].id, on: DayRows.key(for: old))
        let state = AppState(statsStore: StatsStore(persisted: false), habitStore: habits,
                             sleepStore: SleepStore(persisted: false),
                             sessionTypeStore: SessionTypeStore(persisted: false),
                             preferences: PreferencesStore(persisted: false), unlockStore: unlock)

        XCTAssertFalse(state.hasFullHistory)
        XCTAssertNil(state.historyLockedBefore())
        XCTAssertFalse(state.isHistoryLocked(from: old))
    }

    // MARK: - Buying

    @MainActor
    func testBuyingUnlocksAndARefundLocksAgain() async throws {
        // StoreKitTest's daemon refuses a host with no team signature: every
        // session call fails and the purchase comes back `notEntitled`. CI
        // tests unsigned, so this runs in signed local runs only.
        try XCTSkipUnless(Self.hostIsTeamSigned(), "StoreKitTest needs a team-signed test host")
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Lantern", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }

        // A customer since 200 days ago, with 100 days of history.
        let store = UnlockStore(defaults: freshDefaults(), usesCloud: false, build: .appStore,
                                firstDownload: Date().addingTimeInterval(-200 * 86400))
        await store.loadProduct()
        let product = try XCTUnwrap(store.product, "the configuration file's product didn't load")
        XCTAssertEqual(product.id, UnlockStore.productId)
        XCTAssertEqual(product.type, .nonConsumable)
        XCTAssertEqual(store.displayPrice, "$2.00")

        await store.refreshPurchase()
        XCTAssertFalse(store.isPurchased)
        XCTAssertFalse(store.hasFullHistory(firstRecordedDay: Date().addingTimeInterval(-100 * 86400)))

        // Bought as the App Store would sell it. `product.purchase()` wants a
        // window to put its sheet over, which a test host hasn't got; the
        // sheet is Apple's, and what's ours is reading what was bought.
        let bought = try await session.buyProduct(identifier: UnlockStore.productId)
        XCTAssertEqual(bought.productID, UnlockStore.productId)
        await settle(store, purchased: true)
        XCTAssertTrue(store.isPurchased)
        XCTAssertTrue(store.hasFullHistory(firstRecordedDay: Date().addingTimeInterval(-100 * 86400)))

        // A fresh copy — a reinstall, or the other device — finds it too.
        let reinstalled = UnlockStore(defaults: freshDefaults(), usesCloud: false, build: .appStore)
        await settle(reinstalled, purchased: true)
        XCTAssertTrue(reinstalled.isPurchased)

        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: transaction.identifier)
        await settle(store, purchased: false)
        XCTAssertFalse(store.isPurchased)
    }

    /// Whether the app hosting the tests carries a team's signature, rather
    /// than the linker's ad-hoc one a `CODE_SIGNING_ALLOWED=NO` build gets.
    private static func hostIsTeamSigned() -> Bool {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation),
                                            &info) == errSecSuccess,
              let info = info as? [String: Any] else { return false }
        return info[kSecCodeInfoTeamIdentifier as String] != nil
    }

    /// StoreKitTest records a purchase or refund a beat before
    /// `currentEntitlements` reports it; asks again for up to five seconds.
    @MainActor
    private func settle(_ store: UnlockStore, purchased: Bool) async {
        for _ in 0..<50 {
            await store.refreshPurchase()
            if store.isPurchased == purchased { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}
