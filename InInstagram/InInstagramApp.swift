import SwiftUI
import StoreKit

@main
struct InInstagramApp: App {
    @StateObject private var access = Access()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Group {
                if access.status.allowed {
                    ContentView()
                } else if access.status == .checking {
                    ProgressView("Checking purchases…")
                } else {
                    PurchaseView()
                }
            }
            .preferredColorScheme(.dark)
            .tint(PaletteChoice.yellowGreen.left)
            .environmentObject(access)
            .task { await access.observePurchases() }
            .task { await access.retry() }
            .task(id: access.status) { await access.monitorExpiration(for: access.status) }
            .onChange(of: phase) { _, new in
                if new == .active { Task { await access.refresh() } }
            }
        }
    }
}

struct PurchaseView: View {
    @EnvironmentObject var access: Access
    @State private var privacy = false
    private var expired: Bool { access.status == .expired }
    var body: some View {
        ZStack {
            InTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    BrandLogo()
                    Ring(symbol: expired ? "lock" : "photo.on.rectangle.angled", palette: .yellowGreen)
                        .frame(width: 164, height: 164)
                    Text(expired ? "Your trial has ended" : "14 days of full access")
                        .font(.title2.bold())
                    Text(expired ? "Unlock the app to continue. Your saved files stay in Photos or Files." : "Try all features free for 14 days. When the trial ends, you’ll need a one-off purchase to keep using the app. You won’t be charged automatically.")
                        .foregroundStyle(.secondary)
                    Text(Connection.origin == nil ? "This build imports your photos and videos from Files. Instagram link access is not configured." : "Link access requires your own connected Instagram Business or Creator account. You can also import your files.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let full = access.fullProduct {
                        Text("Permanent access · \(full.displayPrice)").font(.headline)
                        if !expired, let trial = access.trialProduct {
                            Button { Task { await access.purchase(trial) } } label: {
                                Text("Start 14-day Trial").frame(maxWidth: .infinity).padding(.vertical, 9)
                            }.buttonStyle(.borderedProminent).foregroundStyle(.black).buttonBorderShape(.capsule)
                        }
                        UnlockButton()
                    }
                    RestoreControls()
                    Button("Privacy policy") { privacy = true }
                        .font(.footnote).sheet(isPresented: $privacy) { PrivacyView() }
                }.frame(maxWidth: 415).padding(26).frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center).disabled(access.isBusy)
            }
        }
    }
}

struct UnlockButton: View {
    @EnvironmentObject var access: Access
    var body: some View {
        if let full = access.fullProduct, access.status != .unlocked {
            Button { Task { await access.purchase(full) } } label: {
                Label("Unlock permanently · \(full.displayPrice)", systemImage: "lock.open")
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
            }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                .tint(PaletteChoice.yellowGreen.right).disabled(access.isBusy)
        }
    }
}

struct RestoreControls: View {
    @EnvironmentObject var access: Access
    var body: some View {
        Button("Restore Purchases") { Task { await access.restore() } }
        if access.isBusy { ProgressView() }
        if access.fullProduct == nil || (access.status == .ready && access.trialProduct == nil) {
            Text("Waiting for App Store products.").font(.footnote).foregroundStyle(.secondary)
            Button("Retry App Store") { Task { await access.retry() } }
        }
        if let message = access.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
    }
}
