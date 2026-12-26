import StoreKit
import SwiftUI

struct VerifiedAccess {
    var unlocked = false
    var trialStart: Date?
    var signedTrialDate = Date.distantPast
    var verificationFailed = false

    mutating func record(_ grant: VerifiedGrant) {
        switch grant {
        case .full:
            unlocked = true
        case .trial(let original, let signed):
            trialStart = min(trialStart ?? original, original)
            signedTrialDate = max(signedTrialDate, signed)
        }
    }
}

enum VerifiedGrant {
    case full
    case trial(original: Date, signed: Date)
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

    @Published private(set) var verificationIssue: String?
    @Published private(set) var checkingAccess = false
    private var confirmed = VerifiedAccess()
    private var refreshGeneration = 0
    private var stopReading: (() -> Void)?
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
            await deliver(transaction)
        }
    }

    private static func grant(for transaction: StoreKit.Transaction) -> VerifiedGrant? {
        guard transaction.productType == .nonConsumable, transaction.revocationDate == nil else { return nil }
        switch transaction.productID {
        case fullID: return .full
        case trialID: return .trial(original: transaction.originalPurchaseDate, signed: transaction.signedDate)
        default: return nil
        }
    }

    private static func verifiedAccess() async -> VerifiedAccess {
        var result = VerifiedAccess()
        for await entry in StoreKit.Transaction.currentEntitlements {
            if Task.isCancelled { break }
            switch entry {
            case .verified(let transaction):
                if let grant = grant(for: transaction) { result.record(grant) }
            case .unverified(let transaction, _):
                if [trialID, fullID].contains(transaction.productID) { result.verificationFailed = true }
            }
        }
        return result
    }

    private func apply(_ verified: VerifiedAccess) {
        confirmed = verified
        verificationIssue = nil
        latestObservedDate = max(latestObservedDate, verified.signedTrialDate)
        status = AccessStatus.resolve(unlocked: verified.unlocked, start: verified.trialStart, now: observedNow)
        if status == .unlocked { cancelPricing() }
    }

    // Deliver a verified update before finishing it, even if the entitlement
    // sequence is still returning the snapshot from before the purchase.
    func receive(_ grant: VerifiedGrant) {
        refreshGeneration += 1
        stopReading?()
        stopReading = nil
        checkingAccess = false
        var next = confirmed
        next.record(grant)
        apply(next)
        message = nil
    }

    private func deliver(_ transaction: StoreKit.Transaction) async {
        if let grant = Self.grant(for: transaction) {
            let firstUpdate = status == .checking
            receive(grant)
            let generation = refreshGeneration
            await transaction.finish()
            if firstUpdate && generation == refreshGeneration && !confirmed.unlocked {
                _ = await refresh(including: grant)
                if options.needsProducts && !loadingPrices { fetchPrices() }
            }
        } else if transaction.revocationDate != nil {
            refreshGeneration += 1
            stopReading?()
            stopReading = nil
            checkingAccess = false
            if transaction.productID == Self.fullID { confirmed.unlocked = false }
            if transaction.productID == Self.trialID { confirmed.trialStart = nil }
            apply(confirmed)
            await transaction.finish()
            if await refresh(), options.needsProducts { fetchPrices() }
        }
    }

    // Finishing the stream releases the caller even if StoreKit ignores cancellation.
    @discardableResult
    func refresh(including grant: VerifiedGrant? = nil) async -> Bool {
        refreshGeneration += 1
        let generation = refreshGeneration
        stopReading?()
        checkingAccess = true
        let (stream, continuation) = AsyncStream<VerifiedAccess>.makeStream()
        stopReading = { continuation.finish() }
        let read = readAccess
        let lookup = Task {
            let snapshot = await read()
            if !Task.isCancelled { continuation.yield(snapshot) }
            continuation.finish()
        }
        let timer = Task { [timeout] in
            do { try await Task.sleep(for: timeout) } catch { return }
            continuation.finish()
        }
        defer {
            lookup.cancel()
            timer.cancel()
            continuation.finish()
            if generation == refreshGeneration { stopReading = nil; checkingAccess = false }
        }
        var iterator = stream.makeAsyncIterator()
        let value = await iterator.next()
        guard generation == refreshGeneration, !Task.isCancelled else { return false }
        guard var value, !value.verificationFailed || value.unlocked else {
            verificationIssue = "The App Store couldn’t verify your purchases. Check your connection, then retry or restore."
            return false
        }
        if let grant { value.record(grant) }
        apply(value)
        return true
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
            self.fullProduct = nil
            self.trialProduct = nil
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
                self.fullProduct = nil
                self.trialProduct = nil
                self.priceIssue = "The App Store couldn’t load pricing. Check your connection and retry."
            }
        }
    }

    func retry() async {
        guard !isBusy else { return }
        message = nil
        guard await refresh(), !isBusy else { return }
        fetchPrices()
    }

    func becameActive() async {
        guard !isBusy, await refresh(), !isBusy, options.needsProducts, !loadingPrices else { return }
        fetchPrices()
    }

    var checkoutUnavailable: Bool {
        isBusy || loadingPrices || checkingAccess || verificationIssue != nil
    }

    // The rendered button supplies the exact offer the customer saw. A tap on
    // an unpriced or outdated button can only request a new quote.
    func purchaseFullAccess(shownPrice: String?) async {
        guard options.showsPurchase, !isBusy, !loadingPrices else { return }
        guard let fullProduct, let shownPrice, shownPrice == fullProduct.displayPrice else {
            await retry()
            return
        }
        await purchase(fullProduct)
    }

    func startTrial(shownPrice: String?) async {
        guard options.canStartTrial, let trialProduct, let shownPrice,
              shownPrice == fullProduct?.displayPrice else { return }
        await purchase(trialProduct)
    }

    private func purchase(_ product: Product) async {
        guard !checkoutUnavailable, options.showsPurchase else { return }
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
                await deliver(transaction)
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
            guard await refresh() else { return }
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

