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

