import Foundation
import StoreKit

// Exercise the actual access controller without authorising a transaction or
// contacting an Apple account. This executable is separate from the iOS target.
@main
struct StoreChecks {
    @MainActor static func waitForPrices(_ access: Access) async throws {
        for _ in 0..<200 {
            if !access.loadingPrices { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        preconditionFailure("Timed out waiting for a price request")
    }

    @MainActor static func main() async throws {
        let started = Date().addingTimeInterval(-3600)
        let old = Date().addingTimeInterval(-15 * 86400)
        let expected = Set([Access.trialID, Access.fullID])
        let data = try Data(contentsOf: URL(fileURLWithPath: "Local.storekit"))
        struct Catalogue: Decodable {
            struct Item: Decodable {
                let productID: String
                let type: String
                let displayPrice: String
            }
            let products: [Item]
        }
        let local = try JSONDecoder().decode(Catalogue.self, from: data).products
        precondition(Set(local.map(\.productID)) == expected && local.count == 2)
        precondition(local.allSatisfy { $0.type == "NonConsumable" })
        for item in local {
            guard let price = Double(item.displayPrice) else { fatalError("Invalid test price") }
            precondition(item.productID == Access.trialID ? price == 0 : price > 0)
        }

        let fresh = Access(readAccess: { VerifiedAccess() }, prices: { ids in
            precondition(Set(ids) == expected)
            return []
        })
        await fresh.retry()
        try await waitForPrices(fresh)
        precondition(fresh.status == .ready && fresh.options.showsPurchase && fresh.options.showsRetry)
        precondition(!fresh.options.canStartTrial && fresh.options.unavailableReason != nil)
        await fresh.purchaseFullAccess(shownPrice: nil)
        try await waitForPrices(fresh)
        precondition(!fresh.status.allowed && !fresh.isBusy)

        let paid = Access(readAccess: { VerifiedAccess(unlocked: true, trialStart: old) },
                          prices: { _ in preconditionFailure("Paid access must not require prices") })
        await paid.retry()
        precondition(paid.status == .unlocked && !paid.loadingPrices && !paid.options.showsPurchase)

        let active = Access(readAccess: { VerifiedAccess(trialStart: started) },
                            prices: { _ in throw URLError(.notConnectedToInternet) })
        await active.retry()
        try await waitForPrices(active)
        precondition(active.status.allowed && active.priceIssue != nil && !active.isBusy)
        precondition(active.status == .trial(started.addingTimeInterval(14 * 86400)))

        let expired = Access(readAccess: { VerifiedAccess(trialStart: old) },
                             prices: { _ in try await Task.sleep(for: .seconds(10)); return [] },
                             sync: {}, timeout: .milliseconds(80))
        await expired.retry()
        precondition(expired.status == .expired && expired.loadingPrices && !expired.isBusy)
        await expired.restore()
        precondition(expired.status == .expired && expired.message != nil)
        try await waitForPrices(expired)
        precondition(expired.priceIssue != nil && !expired.options.showsTrial && expired.options.showsRetry)
        precondition(expired.options.showsPurchase && !expired.isBusy)

        final class StoreFixture { var restored = false }
        let fixture = StoreFixture()
        let restored = Access(readAccess: { VerifiedAccess(unlocked: fixture.restored, trialStart: old) },
                              prices: { _ in try await Task.sleep(for: .seconds(12)); return [] },
                              sync: { fixture.restored = true })
        await restored.retry()
        precondition(restored.loadingPrices && !restored.isBusy)
        await restored.restore()
        precondition(restored.status == .unlocked && !restored.loadingPrices && restored.priceIssue == nil)
        precondition(!restored.options.showsPurchase && !restored.options.showsRetry)
        let slowFixture = StoreFixture()
        let slow = Access(readAccess: {
            if slowFixture.restored { return VerifiedAccess(unlocked: true) }
            try? await Task.sleep(for: .seconds(20))
            return VerifiedAccess(trialStart: old)
        }, prices: { _ in preconditionFailure("Unknown access must not trigger a sale") },
           sync: { slowFixture.restored = true }, timeout: .milliseconds(100))
        await slow.retry()
        precondition(slow.status == .checking && !slow.options.showsPurchase)
        precondition(slow.verificationIssue != nil && !slow.checkingAccess && !slow.isBusy)
        await slow.restore()
        precondition(slow.status == .unlocked && slow.verificationIssue == nil)

        let invalid = Access(readAccess: { VerifiedAccess(verificationFailed: true) })
        await invalid.retry()
        precondition(invalid.status == .checking && invalid.verificationIssue != nil)
        precondition(!invalid.options.canStartTrial && !invalid.options.showsPurchase)
        invalid.receive(.trial(original: old, signed: Date()))
        invalid.receive(.trial(original: started, signed: Date()))
        precondition(invalid.status == .expired && invalid.options.showsPurchase)
        invalid.receive(.full)
        invalid.receive(.trial(original: old, signed: Date()))
        precondition(invalid.status == .unlocked)
        await invalid.becameActive()
        precondition(invalid.status == .unlocked && invalid.verificationIssue != nil)

        let race = Access(readAccess: {
            try? await Task.sleep(for: .seconds(10))
            return VerifiedAccess(trialStart: old)
        }, prices: { _ in preconditionFailure("Late snapshot replaced a purchase") })
        let pendingRead = Task { await race.retry() }
        while !race.checkingAccess { await Task.yield() }
        race.receive(.full)
        await pendingRead.value
        precondition(race.status == .unlocked && !race.checkingAccess && race.verificationIssue == nil)
        print("Verification timeout, retry, invalid receipt and purchase during stale reads passed.")
        print("StoreKit controller passed: empty catalogue, offline trial, timeout, restore during stalled pricing, paid access and ID consistency.")
    }
}
