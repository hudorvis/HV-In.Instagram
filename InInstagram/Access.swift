import StoreKit
import SwiftUI

struct VerifiedAccess {
    var unlocked = false
    var trialStart: Date?
    var signedTrialDate = Date.distantPast
}

@MainActor
final class Access: ObservableObject {
    static let trialID = "au.h-v.in.instagram.trial"
    static let fullID = "au.h-v.in.instagram.full"

    @Published private(set) var status: AccessStatus = .checking
    @Published private(set) var trialProduct: Product?
    @Published private(set) var fullProduct: Product?
    @Published private(set) var isBusy = false
    @Published private(set) var loadingPrices = false
    @Published private(set) var priceIssue: String?
    private var request: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var requestNumber = 0

    // Keep entitlement verification independent of catalogue availability.
    private let readAccess: () async -> VerifiedAccess
    private let prices: ([String]) async throws -> [Product]
    private let sync: () async throws -> Void
    private let timeout: Duration

    init(readAccess: (() async -> VerifiedAccess)? = nil,
         prices: @escaping ([String]) async throws -> [Product] = { try await Product.products(for: $0) },
         sync: @escaping () async throws -> Void = { try await AppStore.sync() },
         timeout: Duration = .seconds(12)) {
        self.readAccess = readAccess ?? { await Access.verifiedAccess() }
        self.prices = prices
        self.sync = sync
        self.timeout = timeout
    }

    @Published private(set) var message: String?

    var options: StoreOptions {
        StoreOptions(status: status, hasTrial: trialProduct != nil, hasFull: fullProduct != nil)
    }

    private var refreshGeneration = 0
    private var latestObservedDate = Date.distantPast

    private var observedNow: Date {
        latestObservedDate = max(latestObservedDate, Date())
        return latestObservedDate
    }

    func observePurchases() async {
        for await result in StoreKit.Transaction.updates {
            guard case .verified(let transaction) = result,
                  transaction.productType == .nonConsumable,
                  [Self.trialID, Self.fullID].contains(transaction.productID)
            else { continue }
            await refresh()
            message = nil
            await transaction.finish()
        }
    }

    private static func verifiedAccess() async -> VerifiedAccess {
        var result = VerifiedAccess()
        for await entry in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = entry,
                  transaction.productType == .nonConsumable,
                  transaction.revocationDate == nil else { continue }
            switch transaction.productID {
            case Self.fullID:
                result.unlocked = true
            case Self.trialID:
                // The restored transaction retains the original start date.
                result.trialStart = min(result.trialStart ?? .distantFuture, transaction.originalPurchaseDate)
                result.signedTrialDate = max(result.signedTrialDate, transaction.signedDate)
            default:
                break
            }
        }

        return result
    }

    func refresh() async {
        refreshGeneration += 1
        let generation = refreshGeneration
        let verified = await readAccess()
        guard generation == refreshGeneration, !Task.isCancelled else { return }
        latestObservedDate = max(latestObservedDate, verified.signedTrialDate)
        status = AccessStatus.resolve(unlocked: verified.unlocked, start: verified.trialStart, now: observedNow)
        if status == .unlocked { cancelPricing() }
    }

    func monitorExpiration(for status: AccessStatus) async {
        guard case .trial(let expiration) = status else { return }
        while !Task.isCancelled {
            let remaining = expiration.timeIntervalSince(observedNow)
            if remaining <= 0 {
                if self.status == status { self.status = .expired }
                return
            }
            do {
                try await Task.sleep(for: .seconds(min(remaining, 15)))
            } catch {
                return
            }
        }
    }

    private func cancelPricing() {
        requestNumber += 1
        request?.cancel()
        watchdog?.cancel()
        request = nil
        watchdog = nil
        loadingPrices = false
        priceIssue = nil
    }

    // A delayed lookup never owns the purchase/restore lock. Discard late responses.
    private func fetchPrices() {
        guard options.showsPurchase else { return }
        cancelPricing()
        let number = requestNumber
        loadingPrices = true
        let lookup = prices
        let timeout = timeout
        watchdog = Task { [weak self] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard let self, self.requestNumber == number else { return }
            self.cancelPricing()
            self.priceIssue = "The App Store took too long to respond. Please retry."
        }
        request = Task { [weak self] in
            do {
                let products = try await lookup([Access.trialID, Access.fullID])
                guard let self, self.requestNumber == number, !Task.isCancelled else { return }
                self.trialProduct = products.first { $0.id == Access.trialID && $0.type == .nonConsumable && $0.price == .zero }
                self.fullProduct = products.first { $0.id == Access.fullID && $0.type == .nonConsumable && $0.price > .zero }
                self.cancelPricing()
            } catch {
                guard let self, self.requestNumber == number, !Task.isCancelled else { return }
                self.cancelPricing()
                self.priceIssue = "The App Store couldn’t load pricing. Check your connection and retry."
            }
        }
    }

    func retry() async {
        guard !isBusy else { return }
        message = nil
        await refresh()
        guard !isBusy, !Task.isCancelled else { return }
        fetchPrices()
    }

    // A retry only obtains the local price. Require a second, priced tap before payment.
    func purchaseFullAccess() async {
        guard options.showsPurchase, !isBusy, !loadingPrices else { return }
        guard let fullProduct else {
            await retry()
            return
        }
        await purchase(fullProduct)
    }

    func purchase(_ product: Product) async {
        guard !isBusy, !loadingPrices, options.showsPurchase else { return }
        if product.id == Self.trialID {
            guard options.canStartTrial, product.price == .zero else { return }
        } else {
            guard product.id == Self.fullID, fullProduct?.id == product.id, product.price > .zero else { return }
        }

        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result,
                      transaction.productID == product.id,
                      transaction.productType == .nonConsumable, transaction.revocationDate == nil else {
                    message = "The App Store purchase could not be verified."
                    return
                }
                await refresh()
                await transaction.finish()
            case .pending:
                message = "Waiting for App Store purchase approval."
            case .userCancelled:
                break
            @unknown default:
                message = "The App Store hasn’t confirmed the purchase yet."
            }
        } catch {
            message = "The purchase could not be completed. Please try again."
        }
    }

    func restore() async {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            try await sync()
            await refresh()
            switch status {
            case .ready: message = "No previous trial or purchase was found for this Apple Account."
            case .expired: message = "The restored trial has ended. No permanent purchase was found."
            case .trial: message = "Your existing trial has been restored."
            case .unlocked: message = "Full access restored."
            case .checking: break
            }
            if options.needsProducts && !loadingPrices { fetchPrices() }
        } catch {
            message = "The App Store could not restore purchases. Please try again."
        }
    }
}

