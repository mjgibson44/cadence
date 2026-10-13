import Foundation
import Observation
import StoreKit
import SwiftUI

/// Lantern's one purchase: everything before the last seven days
/// (`HistoryWindow`), bought once.
///
/// What's owned comes from StoreKit's own record of this Apple ID, so it
/// follows a reinstall and reaches the other device with nothing of ours
/// saved: the Mac and iPhone apps share a bundle id, and so one App Store
/// record and one purchase.
///
/// Who doesn't need to buy it is `EarlyAccess`; this finds out where the copy
/// came from, and carries the iCloud flag the test builds leave behind.
@Observable
final class UnlockStore {
    static let productId = "com.mjgibson44.cadence.unlock"
    /// What the card says it costs when the store has no product to ask.
    static let fallbackPrice = "$2"

    /// Told whenever what's shown might have changed — bought, refunded,
    /// found to be early, previewing — so the widgets can be told too.
    var onChange: (() -> Void)?

    /// Bought, on this Apple ID.
    private(set) var isPurchased = false { didSet { if isPurchased != oldValue { onChange?() } } }
    /// The product as the App Store has it, for its price. Nil until it
    /// loads — and for good in a build the store doesn't sell to.
    private(set) var product: Product?
    /// Where this copy came from. Nil until it's been asked.
    private(set) var build: EarlyAccess.Build? { didSet { if build != oldValue { onChange?() } } }
    /// When this Apple ID first downloaded Lantern from the App Store.
    private(set) var firstDownload: Date?
    /// Some TestFlight or local copy on this Apple ID ran: see `EarlyAccess`.
    private(set) var isFlaggedEarly: Bool { didSet { if isFlaggedEarly != oldValue { onChange?() } } }
    private(set) var isPurchasing = false
    /// The last purchase or restore that went wrong, said for a person.
    private(set) var lastError: String?

    /// Test builds only: act as a customer who has just downloaded Lantern
    /// from the App Store, so the lock can be seen and bought through
    /// without a release. Ignored in the App Store build itself.
    var previewsAsNewCustomer: Bool {
        didSet {
            defaults.set(previewsAsNewCustomer, forKey: Keys.preview)
            previewPurchased = false
            onChange?()
        }
    }
    /// A purchase pretended in preview, where the store has no product to
    /// sell yet. Forgotten on quitting, or on switching preview off.
    private(set) var previewPurchased = false { didSet { if previewPurchased != oldValue { onChange?() } } }

    private let defaults: UserDefaults
    private let usesCloud: Bool
    private var updates: Task<Void, Never>?
    private var cloudObserver: NSObjectProtocol?
    private var started = false

    private enum Keys {
        static let earlyUser = "unlock.earlyUser"
        static let preview = "unlock.previewAsNewCustomer"
    }

    /// `build` and `firstDownload` are for tests, which can't be any build
    /// but their own; the app finds both out in `start()`.
    init(defaults: UserDefaults = .standard,
         usesCloud: Bool = CloudKeyValueTransport.isAvailable && !SyncService.isRunningTests,
         build: EarlyAccess.Build? = nil, firstDownload: Date? = nil) {
        self.defaults = defaults
        self.usesCloud = usesCloud
        self.build = build
        self.firstDownload = firstDownload
        previewsAsNewCustomer = defaults.bool(forKey: Keys.preview)
        isFlaggedEarly = defaults.bool(forKey: Keys.earlyUser)
            || (usesCloud && NSUbiquitousKeyValueStore.default.bool(forKey: Keys.earlyUser))
    }

    deinit {
        updates?.cancel()
        if let cloudObserver { NotificationCenter.default.removeObserver(cloudObserver) }
    }

    // MARK: - Reading

    /// Whether this copy may preview as a new customer: anything but the App
    /// Store build.
    var canPreview: Bool { build == .testFlight || build == .local }
    var isPreviewing: Bool { previewsAsNewCustomer && canPreview }

    /// Early, as `EarlyAccess` has it — unless previewing, which pretends not.
    func isEarly(firstRecordedDay: Date?) -> Bool {
        guard !isPreviewing else { return false }
        return EarlyAccess.isEarly(build: build, flagged: isFlaggedEarly,
                                   firstRecordedDay: firstRecordedDay, firstDownload: firstDownload)
    }

    /// Everything shows: bought, pretended bought in preview, or early.
    func hasFullHistory(firstRecordedDay: Date?) -> Bool {
        isPurchased || previewPurchased || isEarly(firstRecordedDay: firstRecordedDay)
    }

    var displayPrice: String { product?.displayPrice ?? Self.fallbackPrice }

    // MARK: - Starting

    /// Once, as the app first appears. Not under tests: they drive StoreKit
    /// themselves, against a configuration file.
    func start() {
        guard !started, !SyncService.isRunningTests else { return }
        started = true
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refreshPurchase()
            }
        }
        if usesCloud {
            cloudObserver = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: NSUbiquitousKeyValueStore.default, queue: .main
            ) { [weak self] _ in
                guard NSUbiquitousKeyValueStore.default.bool(forKey: Keys.earlyUser) else { return }
                self?.isFlaggedEarly = true
            }
        }
        Task { @MainActor [weak self] in
            await self?.findBuild()
            await self?.refreshPurchase()
            await self?.loadProduct()
        }
    }

    /// Where this copy came from, and leaves the early flag if it's a test
    /// build.
    @MainActor
    func findBuild() async {
        // A copy with no receipt at all never came through the store: it was
        // built here. Asked first because asking StoreKit for such a copy's
        // app transaction can put up an App Store sign-in.
        guard let receipt = Bundle.main.appStoreReceiptURL,
              FileManager.default.fileExists(atPath: receipt.path) else {
            build = .local
            return
        }
        // Couldn't ask — offline on a first launch, say. Left unknown, which
        // reads as open, and asked again next time.
        guard let result = try? await AppTransaction.shared else { return }
        let transaction: AppTransaction
        switch result {
        case .verified(let verified): transaction = verified
        // Not signed by the App Store: not to be believed about being a test
        // build, nor about when it was downloaded.
        case .unverified:
            build = .appStore
            return
        }
        firstDownload = transaction.originalPurchaseDate
        if transaction.environment == .production {
            build = .appStore
        } else {
            build = .testFlight
            markEarly()
        }
    }

    /// Leaves word, on this device and in iCloud, that this Apple ID had
    /// Lantern before it was sold.
    func markEarly() {
        isFlaggedEarly = true
        defaults.set(true, forKey: Keys.earlyUser)
        if usesCloud {
            NSUbiquitousKeyValueStore.default.set(true, forKey: Keys.earlyUser)
            NSUbiquitousKeyValueStore.default.synchronize()
        }
    }

    @MainActor
    func loadProduct() async {
        product = try? await Product.products(for: [Self.productId]).first
    }

    @MainActor
    func refreshPurchase() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productId,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        isPurchased = owned
    }

    // MARK: - Buying

    /// Buys through the purchase action SwiftUI hands the view, which knows
    /// which window or scene to put the App Store's sheet over. In preview,
    /// with nothing in the store to sell, it pretends instead.
    @MainActor
    func buy(with purchase: PurchaseAction) async {
        lastError = nil
        guard let product else {
            if isPreviewing {
                previewPurchased = true
            } else {
                lastError = "Couldn’t reach the App Store. Try again in a moment."
            }
            return
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            await handle(try await purchase(product))
        } catch {
            lastError = "The purchase didn’t go through. \(error.localizedDescription)"
        }
    }

    @MainActor
    func handle(_ result: Product.PurchaseResult) async {
        switch result {
        case .success(.verified(let transaction)):
            await transaction.finish()
            await refreshPurchase()
        case .success(.unverified):
            lastError = "The App Store couldn’t confirm the purchase."
        case .pending, .userCancelled:
            break
        @unknown default:
            break
        }
    }

    /// Asks the App Store again what this Apple ID owns — App Review insists
    /// there's a way to.
    @MainActor
    func restore() async {
        lastError = nil
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return
        } catch {
            lastError = "Couldn’t restore. \(error.localizedDescription)"
        }
        await refreshPurchase()
        if !isPurchased, lastError == nil {
            lastError = "No purchase found for this Apple Account."
        }
    }
}
