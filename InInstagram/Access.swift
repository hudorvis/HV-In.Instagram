import StoreKit
import SwiftUI

@MainActor
final class Access: ObservableObject {
    static let trialID = "au.h-v.in.instagram.trial"
    static let fullID = "au.h-v.in.instagram.full"

    @Published private(set) var status: AccessStatus = .checking
    @Published private(set) var trialProduct: Product?
    @Published private(set) var fullProduct: Product?
    @Published private(set) var isBusy = false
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

    func refresh() async {
        refreshGeneration += 1
        let generation = refreshGeneration
        var hasFullAccess = false
        var trialStart: Date?
        var signedTrialDate = Date.distantPast
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.productType == .nonConsumable,
                  transaction.revocationDate == nil else { continue }
            switch transaction.productID {
            case Self.fullID:
                hasFullAccess = true
            case Self.trialID:
                // The restored transaction retains the original start date.
                trialStart = min(trialStart ?? .distantFuture, transaction.originalPurchaseDate)
                signedTrialDate = max(signedTrialDate, transaction.signedDate)
            default:
                break
            }
        }

        guard generation == refreshGeneration, !Task.isCancelled else { return }
        latestObservedDate = max(latestObservedDate, signedTrialDate)
        status = AccessStatus.resolve(unlocked: hasFullAccess, start: trialStart, now: observedNow)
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

    func loadProducts() async {
        do {
            let products = try await Product.products(for: [Self.trialID, Self.fullID])
            trialProduct = products.first { $0.id == Self.trialID && $0.type == .nonConsumable && $0.price == .zero }
            fullProduct = products.first { $0.id == Self.fullID && $0.type == .nonConsumable }
        } catch {
            message = "The App Store prices couldn’t be loaded. Please try again."
        }
    }

    func retry() async {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        async let pricing: Void = loadProducts()
        await refresh()
        await pricing
    }

    // A retry only obtains the local price. Require a second, priced tap before payment.
    func purchaseFullAccess() async {
        guard options.showsPurchase, !isBusy else { return }
        guard let fullProduct else {
            await retry()
            return
        }
        await purchase(fullProduct)
    }

    func purchase(_ product: Product) async {
        guard !isBusy, status != .checking, status != .unlocked else { return }
        if product.id == Self.trialID {
            guard options.canStartTrial, product.price == .zero else { return }
        } else {
            guard product.id == Self.fullID else { return }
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
            try await AppStore.sync()

            await refresh()
            await loadProducts()
            if status == .ready, message == nil {
                message = "No previous In.Instagram purchase or trial was found."
            }
        } catch {
            message = "The App Store could not restore purchases. Please try again."
        }
    }
}

