import SwiftUI
import AVKit

struct Ring: View {
    let symbol: String
    let palette: PaletteChoice
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().stroke(palette.left, lineWidth: 4)
                Circle().trim(from: 0, to: 0.5).stroke(palette.right, lineWidth: 4).rotationEffect(.degrees(-49))
                Image(systemName: symbol).resizable().scaledToFit()
                    .symbolRenderingMode(.palette).foregroundStyle(.white, palette.right)
                    .frame(width: side * 0.42, height: side * 0.42)
            }.frame(width: side, height: side).position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }.accessibilityHidden(true)
    }
}

struct MediaPage: View {
    let item: Item
    let active: Bool
    @State private var player: AVPlayer?
    @State private var photo: UIImage?
    var body: some View {
        ZStack {
            if item.details.kind == .video {
                if let player { VideoPlayer(player: player) }
                else if let bytes = item.preview, let image = UIImage(data: bytes) {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else if let photo {
                Image(uiImage: photo).resizable().scaledToFit()
            } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: active) {
            guard active else { player?.pause(); player = nil; photo = nil; return }
            if item.details.kind == .video {
                player = AVPlayer(url: item.file)
            } else {
                let url = item.file
                let decoded = await Task.detached(priority: .userInitiated) { MediaReader.image(url, size: 3072) }.value
                if !Task.isCancelled, let decoded { photo = UIImage(cgImage: decoded) }
            }
        }
        .onDisappear { player?.pause() }
    }
}

struct Gallery: View {
    let items: [Item]
    @Binding var index: Int
    @Binding var full: Bool
    let expanded: Bool
    var body: some View {
        VStack(spacing: 10) {
            TabView(selection: $index) {
                ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                    MediaPage(item: item, active: index == offset && full == expanded)
                        .overlay {
                            if item.details.kind == .photo {
                                Color.clear.contentShape(Rectangle()).onTapGesture { full.toggle() }
                                    .accessibilityHidden(true)
                            }
                        }
                        .tag(offset)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
                .overlay(alignment: .topTrailing) {
                    Button { full.toggle() } label: {
                        Image(systemName: expanded ? "xmark" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                    }.tint(.white).padding(6).accessibilityLabel(expanded ? "Close" : "Full screen")
                }
            if items.indices.contains(index) {
                let info = items[index].details
                HStack(spacing: 8) {
                    if items.count > 1 {
                        Button { index -= 1 } label: { Image(systemName: "chevron.left").frame(width: 32, height: 38) }
                            .disabled(index == 0).accessibilityLabel("Previous")
                    }
                    VStack(spacing: 4) {
                        if items.count > 1 { Text("\(index + 1) of \(items.count)").foregroundStyle(.secondary) }
                        Text(info.summary).fontWeight(.medium)
                        Text(info.info).foregroundStyle(.secondary)
                    }.lineLimit(1).minimumScaleFactor(0.7).font(.footnote.monospacedDigit())
                    if items.count > 1 {
                        Button { index += 1 } label: { Image(systemName: "chevron.right").frame(width: 32, height: 38) }
                            .disabled(index == items.count - 1).accessibilityLabel("Next")
                    }
                }
            }
        }
    }
}

struct FileExport: UIViewControllerRepresentable {
    let urls: [URL]
    var completion: (Int) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: urls, asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: (Int) -> Void
        init(completion: @escaping (Int) -> Void) { self.completion = completion }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            completion(urls.count)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { completion(0) }
    }
}
