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
                    ProgressView("Checking purchases…")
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
                guard new == .active else { return }
                Task {
                    if access.options.needsProducts && !access.isBusy {
                        await access.retry()
                    } else {
                        await access.refresh()
                    }
                }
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
                VStack(spacing: 22) {
                    BrandLogo()
                    Ring(symbol: expired ? "lock" : "photo.on.rectangle.angled", palette: .yellowGreen)
                        .frame(width: 164, height: 164)
                    Text(expired ? "Your Trial Has Expired" : "14 Days of Full Access")
                        .font(.title2.bold())
                    Text(expired ? "Make a one-off purchase to continue. Your saved files stay in Photos or Files." : "Try all features free for 14 days. When the trial ends, you’ll need a one-off purchase to keep using the app. You won’t be charged automatically.")
                        .foregroundStyle(.secondary)
                    Text(Connection.origin == nil ? "This build imports your photos and videos from Files. Instagram link access is not configured." : "Link access requires your own connected Instagram Business or Creator account. You can also import your files.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !expired && access.options.showsTrial {
                        Button {
                            guard let trial = access.trialProduct else { return }
                            Task { await access.purchase(trial) }
                        } label: {
                            Text("Start 14-day Trial").frame(maxWidth: .infinity).padding(.vertical, 9)
                        }.buttonStyle(.borderedProminent).foregroundStyle(.black).buttonBorderShape(.capsule)
                            .disabled(!access.options.canStartTrial || access.isBusy)
                    }
                    UnlockButton()
                    RestoreControls()
                    Button("Privacy policy") { privacy = true }
                        .font(.footnote).sheet(isPresented: $privacy) { PrivacyView() }
                }.frame(maxWidth: 415).padding(26).frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

struct UnlockButton: View {
    @EnvironmentObject var access: Access
    var body: some View {
        if access.options.showsPurchase {
            let title = access.fullProduct.map { "Purchase App · " + $0.displayPrice } ?? "Purchase App"
            Button { Task { await access.purchaseFullAccess() } } label: {
                Label(title, systemImage: "lock.open")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
            }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .tint(PaletteChoice.yellowGreen.right).foregroundStyle(.black)
                .disabled(access.isBusy)
                .accessibilityHint(access.fullProduct == nil ? "Check the App Store price again" : "One-time purchase for permanent access")
        }
    }
}

struct RestoreControls: View {
    @EnvironmentObject var access: Access
    var body: some View {
        Button("Restore Purchases") { Task { await access.restore() } }
            .disabled(access.isBusy)
        if access.isBusy {
            ProgressView("Contacting the App Store…")
        } else if let reason = access.options.unavailableReason {
            Text(reason).font(.footnote).foregroundStyle(.secondary)
            Button("Retry App Store") { Task { await access.retry() } }
        }
        if let message = access.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
    }
}
