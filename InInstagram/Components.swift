import SwiftUI

struct BrandLogo: View {
    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: -1) {
                Text("In").font(.system(size: 35, weight: .semibold, design: .rounded)).tracking(-0.8)
                Text(".").font(.system(size: 35, weight: .heavy, design: .rounded))
                    .foregroundStyle(PaletteChoice.yellowGreen.left).shadow(color: PaletteChoice.yellowGreen.left.opacity(0.72), radius: 5)
                Text("Instagram").font(.system(size: 35, weight: .light, design: .rounded)).tracking(-0.9)
            }.foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Capsule().fill(LinearGradient(colors: [PaletteChoice.yellowGreen.left, PaletteChoice.yellowGreen.right], startPoint: .leading, endPoint: .trailing))
                .frame(width: 56, height: 2).opacity(0.88).shadow(color: PaletteChoice.yellowGreen.right.opacity(0.30), radius: 3)
        }.padding(.top, 7).padding(.bottom, 11).accessibilityElement(children: .ignore).accessibilityLabel("In.Instagram")
    }
}

struct SegmentedPill<Option: Identifiable & Equatable>: View {
    let options: [Option]
    @Binding var selection: Option
    var primary = false
    var swatches: ((Option) -> (Color, Color))? = nil
    let title: (Option) -> String
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { item in
                Button { selection = item } label: {
                    HStack(spacing: swatches == nil ? 0 : 4) {
                        if let pair = swatches?(item) {
                            Circle().fill(pair.0).frame(width: 6, height: 6)
                            Circle().fill(pair.1).frame(width: 6, height: 6)
                        }
                        Text(title(item))
                    }.font(.system(size: primary ? 15 : (swatches == nil ? 12 : 11), weight: selection == item ? .semibold : .regular))
                        .foregroundStyle(selection == item ? .white : .white.opacity(primary ? 0.62 : 0.60))
                        .lineLimit(1).minimumScaleFactor(0.72).frame(maxWidth: .infinity).frame(height: primary ? 38 : (swatches == nil ? 35 : 34))
                        .background { if selection == item { Capsule().fill(.white.opacity(0.14)) } }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selection == item ? .isSelected : [])
            }
        }.padding(3).background(Capsule().fill(.white.opacity(primary ? 0.05 : 0.045)))
            .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
    }
}

struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Hudor Visual · In.Instagram").font(.headline)
                    Text("Media and history").font(.title3.bold())
                    Text("You choose the files. Previews are made on this device. The app requests permission to add items to Photos when you save. It does not scan your Photos library. Files providers and iCloud may sync saved copies under your own settings.")
                    Text("Photos history holds up to 500 local thumbnails, file fingerprints, details, post links and save dates. Clear History removes this index without touching saved files. Clear removes the current preview. Deleting the app removes local app data.")
                    Text("Purchases").font(.title3.bold())
                    Text("Apple handles payments and provides signed transactions to check your trial and unlock. Removing this app does not erase your App Store transactions. The app has no third-party analytics or advertising SDK.")
                    if Connection.origin != nil {
                        Text("Optional Instagram connection").font(.title3.bold())
                        Text("Instagram handles your sign-in. The developer’s login service on Cloudflare processes the authorisation code, temporary token, network address and request information. The service code does not store login details. The app holds the token in memory and requests your media directly from Meta. The app reads the clipboard only when you tap Paste Link.")
                        Text("Disconnect in Settings to forget the token. To revoke ongoing permission, remove the app in your Instagram account’s Apps and Websites settings. Clear History separately to remove thumbnails and post links.")
                        Link("Meta privacy policy", destination: URL(string: "https://privacycenter.instagram.com/policy/")!)
                    }
                    Text("Support").font(.title3.bold())
                    Text("For privacy or support questions, contact Hudor Visual through the support page. Do not share private files, credentials or access tokens in a public issue.")
                    Link("Hudor Visual support", destination: URL(string: "https://github.com/hudorvis/HV-In.Instagram/issues")!)
                }.frame(maxWidth: 600, alignment: .leading).padding(22)
            }.navigationTitle("Privacy policy").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
    }
}
