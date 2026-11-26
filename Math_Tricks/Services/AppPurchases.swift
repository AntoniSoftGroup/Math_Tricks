import StoreKit
import UIKit

@MainActor
final class AppPurchases {
    static let shared = AppPurchases()
    static let changed = Notification.Name("AppPurchasesChanged")
    static let fullVersionID = "remove_ads_v1"
    static let weeklyID = "math_tricks_premium_weekly"
    static let monthlyID = "math_tricks_premium_monthly"
    static let lifetimeID = "math_tricks_premium_lifetime"
    static let productIDs = [fullVersionID, weeklyID, monthlyID, lifetimeID]
    private var purchasedFullVersion = false
    private(set) var hasLifetime = false
    private(set) var hasSubscription = false
    var hasPremium: Bool { AppConstants.simulatePro || hasLifetime || hasSubscription }
    var hasPermanentFullVersion: Bool { AppConstants.simulatePro || purchasedFullVersion || hasLifetime }
    private(set) var products: [Product] = []
    private(set) var trialProductIDs = Set<String>()
    private var monitor: Task<Void, Never>?
    private func validProduct(_ transaction: Transaction) -> Bool {
        guard Self.productIDs.contains(transaction.productID) else { return false }
        return transaction.productType == (transaction.productID == Self.weeklyID || transaction.productID == Self.monthlyID ? .autoRenewable : .nonConsumable)
    }
    var hasFullVersion: Bool { AppConstants.simulatePro || purchasedFullVersion || hasPremium }
    private(set) var isReady = false
    private var fullVersionProduct: Product?
    var fullVersionPrice: String? { fullVersionProduct.map { AppNumberNotation.digits($0.displayPrice) } }
    private var updates: Task<Void, Never>?
    private var busy = false
    private var entitlementRefresh: (id: UUID, task: Task<Void, Never>)?
    private var revokedTransactionIDs = Set<UInt64>()

    static func text(_ key: String) -> String { CatalogText.ui(key) }

    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard case .verified(let transaction) = result,
                      self?.validProduct(transaction) == true else { continue }
                guard let self else { return }
                log(transaction, reason: "update")
                if transaction.revocationDate != nil { revokedTransactionIDs.insert(transaction.id) }
                else { revokedTransactionIDs.remove(transaction.id) }
                await refreshEntitlements(reason: "update")
                await transaction.finish()
            }
        }
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled, let self else { return }
                await self.refreshEntitlements(reason: "periodic")
            }
        }
        Task {
            await refreshEntitlements(reason: "startup")
            for await result in Transaction.unfinished {
                guard case .verified(let transaction) = result,
                      validProduct(transaction) else { continue }
                await transaction.finish()
            }
            _ = try? await loadFullVersionProduct()
        }
    }

    @discardableResult
    func loadFullVersionProduct() async throws -> Product? {
        let available = try await Product.products(for: Self.productIDs).filter {
            ($0.id == Self.weeklyID || $0.id == Self.monthlyID) ? $0.type == .autoRenewable : $0.type == .nonConsumable
        }
        products = available
        _ = await refreshTrialEligibility()
        fullVersionProduct = available.first { $0.id == Self.fullVersionID }
        NotificationCenter.default.post(name: Self.changed, object: self)
        return fullVersionProduct
    }

    private func refreshTrialEligibility() async -> Bool {
        var eligible = Set<String>()
        for product in products where [Self.weeklyID, Self.monthlyID].contains(product.id) {
            if let subscription = product.subscription, let intro = subscription.introductoryOffer,
               intro.paymentMode == .freeTrial, intro.period.unit == .day, intro.period.value == 3,
               await subscription.isEligibleForIntroOffer {
                eligible.insert(product.id)
            }
        }
        let changed = trialProductIDs != eligible
        trialProductIDs = eligible
        return changed
    }

    func refreshEntitlements(reason: String = "refresh") async {
        let id = UUID()
        let previous = entitlementRefresh?.task
        // Serialize checks so every caller waits for its own fresh StoreKit result.
        let task = Task {
            await previous?.value
            await self.readEntitlements(reason: reason)
        }
        entitlementRefresh = (id, task)
        await task.value
        if entitlementRefresh?.id == id { entitlementRefresh = nil }
    }

    private func readEntitlements(reason: String) async {
        var entitledTransactionIDs = Set<UInt64>()
        var lifetime = false, subscription = false
        for await result in Transaction.currentEntitlements {
            switch result {
            case .verified(let transaction):
                guard validProduct(transaction) else { continue }
                log(transaction, reason: reason)
                if transaction.revocationDate != nil { revokedTransactionIDs.insert(transaction.id) }
                if transaction.revocationDate == nil, !revokedTransactionIDs.contains(transaction.id) {
                    if transaction.productID == Self.fullVersionID { entitledTransactionIDs.insert(transaction.id) }
                    if transaction.productID == Self.lifetimeID { lifetime = true }
                    if transaction.productType == .autoRenewable { subscription = true }
                }
            case .unverified(let transaction, let error):
                guard validProduct(transaction) else { continue }
                #if DEBUG
                NSLog("StoreKit PRO [%@]: unverified transaction=%@ error=%@", reason, String(transaction.id), error.localizedDescription)
                #endif
            }
        }
        let purchased = !entitledTransactionIDs.subtracting(revokedTransactionIDs).isEmpty
        let trialChanged = await refreshTrialEligibility()
        let changed = trialChanged || !isReady || purchasedFullVersion != purchased || hasLifetime != lifetime || hasSubscription != subscription
        hasLifetime = lifetime; hasSubscription = subscription
        purchasedFullVersion = purchased
        isReady = true
        #if DEBUG
        NSLog("StoreKit PRO [%@]: purchased=%@ simulatePro=%@", reason, String(purchased), String(AppConstants.simulatePro))
        #endif
        if changed { NotificationCenter.default.post(name: Self.changed, object: self) }
    }

    private func log(_ transaction: Transaction, reason: String) {
        #if DEBUG
        let environment: String
        if #available(iOS 16.0, *) { environment = transaction.environment.rawValue }
        else { environment = transaction.environmentStringRepresentation }
        NSLog("StoreKit PRO [%@]: environment=%@ transaction=%@ purchasedAt=%@ revokedAt=%@", reason,
              environment, String(transaction.id), transaction.purchaseDate.description,
              transaction.revocationDate?.description ?? "none")
        #endif
    }

    func present(from presenter: UIViewController, data: AppDataStore, granted: (() -> Void)? = nil) {
        guard presenter.presentedViewController == nil else { return }
        presenter.present(PremiumViewController(data: data, granted: granted), animated: false)
    }

    func purchase(_ product: Product) async -> String? {
        guard !busy, Self.productIDs.contains(product.id) else { return nil }
        busy = true; defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result, validProduct(transaction), transaction.productID == product.id else { return "pro.verification_error" }
                await refreshEntitlements(reason: "purchase")
                await transaction.finish()
                return (product.id == Self.fullVersionID ? hasFullVersion : hasPremium) ? "pro.active" : "pro.verification_error"
            case .pending: return "pro.pending"
            case .userCancelled: return nil
            @unknown default: return "pro.error"
            }
        } catch { return "pro.error" }
    }

    func restorePurchases() async -> String {
        guard !busy else { return "pro.error" }
        busy = true; defer { busy = false }
        do {
            try await AppStore.sync()
            await refreshEntitlements(reason: "restore")
            _ = try? await loadFullVersionProduct()
            return hasFullVersion ? "pro.active" : "pro.not_found"
        } catch { return "pro.error" }
    }
}
