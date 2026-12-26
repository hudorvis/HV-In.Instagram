import SwiftUI
import StoreKit

@main
struct InInstagramApp: App {
    @StateObject private var access = Access()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            // Keep StoreKit tasks on one stable parent when the licence changes screens.
            ZStack {
                switch access.status.screen(at: Date()) {
                case .checking:
                    if access.verificationIssue != nil {
                        ScrollView {
                            VStack(spacing: 14) {
                                BrandLogo()
                                Text("Check App Store Access").font(.title3.bold())
                                RestoreControls()
                            }.frame(maxWidth: 430).padding(24)
                                .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                        }
                        .background(InTheme.background.ignoresSafeArea())
                    } else {
                        ProgressView("Checking purchases…")
                    }
                case .home:
                    ContentView()
                case .expired:
                    PurchaseView(expired: true)
                }
            }
            .preferredColorScheme(.dark)
            .tint(PaletteChoice.yellowGreen.left)
            .environmentObject(access)
            .task { await access.observePurchases() }
            .task { await access.retry() }
            .task(id: access.status) { await access.monitorExpiration(for: access.status) }
            .onChange(of: phase) { _, new in
                guard new == .active, access.status != .checking || access.verificationIssue != nil else { return }
                Task { await access.becameActive() }
            }
        }
    }
}

struct PurchaseView: View {
    @EnvironmentObject var access: Access
    @State private var privacy = false
    let expired: Bool
    var body: some View {
        ZStack {
            InTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    BrandLogo()
                    Text(expired ? "Your Trial Has Expired" : "14 Days of Full Access")
                        .font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Text(expired
                         ? "Purchase the app once to continue. Previously saved photos and videos stay on your device."
                         : "Try all features free for 14 days. After that, a one-off purchase is required to continue. There’s no automatic charge.")
                        .font(.body)
                    if !expired && access.options.showsTrial {
                        let price = access.fullProduct?.displayPrice
                        Button {
                            Task { await access.startTrial(shownPrice: price) }
                        } label: {
                            Text("Start 14-day Trial").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent).foregroundStyle(.black).buttonBorderShape(.capsule)
                        .disabled(!access.options.canStartTrial || access.checkoutUnavailable)
                        .accessibilityIdentifier("access.trial")
                    }
                    UnlockButton()
                    RestoreControls()
                    Text(Connection.origin == nil
                         ? "This build imports from Files. Instagram links are unavailable."
                         : "Links are limited to posts from your connected Instagram Business or Creator account.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Privacy policy") { privacy = true }
                        .font(.footnote).sheet(isPresented: $privacy) { PrivacyView() }
                }.frame(maxWidth: 430).padding(.horizontal, 24).padding(.vertical, 18)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
            }
        }
    }
}

struct UnlockButton: View {
    @EnvironmentObject var access: Access
    var body: some View {
        if access.options.showsPurchase {
            let price = access.fullProduct?.displayPrice
            Button { Task { await access.purchaseFullAccess(shownPrice: price) } } label: {
                VStack(spacing: 2) {
                    Text("Purchase App").font(.headline)
                    if let price {
                        Text("One-off payment · " + price).font(.subheadline)
                    }
                }.frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            .tint(PaletteChoice.yellowGreen.right).foregroundStyle(.black)
            .disabled(access.checkoutUnavailable)
            .accessibilityIdentifier("access.purchase")
            .accessibilityHint(access.fullProduct == nil ? "Check the App Store price again" : "One-time purchase for permanent access")
        }
    }
}

struct RestoreControls: View {
    @EnvironmentObject var access: Access
    var body: some View {
        Button("Restore Purchases") { Task { await access.restore() } }
            .buttonStyle(.borderless).disabled(access.isBusy)
            .frame(minHeight: 36).accessibilityIdentifier("access.restore")
        if access.options.showsRetry || access.verificationIssue != nil {
            Button("Retry App Store") { Task { await access.retry() } }
                .buttonStyle(.borderless).disabled(access.isBusy)
                .frame(minHeight: 36).accessibilityIdentifier("access.retry")
        }
        if access.isBusy || access.loadingPrices || access.checkingAccess {
            ProgressView(access.isBusy || access.checkingAccess ? "Contacting the App Store…" : "Checking App Store prices…")
                .font(.footnote)
        } else if let reason = access.priceIssue ?? access.options.unavailableReason {
            Text(reason).font(.footnote).foregroundStyle(.secondary)
            if access.options.needsProducts {
                DisclosureGroup("App Store Details") {
                    VStack(alignment: .leading, spacing: 6) {
                        if access.options.showsTrial {
                            Text("Trial · " + (access.trialProduct == nil ? "Unavailable" : "Available"))
                            Text(Access.trialID).font(.caption.monospaced())
                        }
                        Text("Full Access · " + (access.fullProduct == nil ? "Unavailable" : "Available"))
                        Text(Access.fullID).font(.caption.monospaced())
                    }
                    .multilineTextAlignment(.leading).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                }.font(.footnote).foregroundStyle(.secondary)
            }
        }
        if let issue = access.verificationIssue {
            Text(issue).font(.footnote).foregroundStyle(.secondary)
        }
        if let message = access.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
    }
}
