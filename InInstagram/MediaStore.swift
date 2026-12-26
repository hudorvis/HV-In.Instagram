import Foundation
import Photos
import CryptoKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import SwiftUI

actor MediaReader {
    private let fm = FileManager.default
    // Clear leftovers once per process. A new screen must never delete files
    // held by a previous reader while Photos is still copying them.
    private static let root: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("InMedia", isDirectory: true)
        try? FileManager.default.removeItem(at: url)
        return url
    }()
    private let scratch = MediaReader.root.appendingPathComponent(UUID().uuidString, isDirectory: true)

    deinit { try? FileManager.default.removeItem(at: scratch) }

    func reset() { try? fm.removeItem(at: scratch) }

    func read(_ url: URL, link: URL?) async throws -> Item {
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        let raw = scratch.appendingPathComponent(UUID().uuidString)
        let ext: String
        if link != nil {
            let (temp, response) = try await InstagramAPI.session.download(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let type = http.mimeType.flatMap({ UTType(mimeType: $0) }),
                  type.conforms(to: .image) || type.conforms(to: .movie),
                  let suffix = type.preferredFilenameExtension else {
                try? fm.removeItem(at: temp)
                throw Notice("The media link expired or returned an unsupported file. Load the post again.")
            }
            ext = suffix
            try fm.moveItem(at: temp, to: raw)
        } else {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            ext = url.pathExtension.lowercased()
            var coordinationError: NSError?
            var copyError: Error?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
                do { try FileManager.default.copyItem(at: file, to: raw) } catch { copyError = error }
            }
            if let coordinationError { throw coordinationError }
            if let copyError { throw copyError }
        }
        let file = raw.appendingPathExtension(ext)
        try fm.moveItem(at: raw, to: file)
        guard let type = UTType(filenameExtension: ext) else { throw Notice("Unsupported file format.") }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var digest = SHA256()
        var bytes: Int64 = 0
        while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
            try Task.checkCancellation()
            digest.update(data: data)
            bytes += Int64(data.count)
        }
        let key = digest.finalize().map { String(format: "%02x", $0) }.joined()
        var w = 0, h = 0
        var duration: Double?, fps: Double?
        let kind: MediaKind
        var thumbnail: CGImage?
        if type.conforms(to: .image),
           let src = CGImageSourceCreateWithURL(file as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? Int,
           let height = props[kCGImagePropertyPixelHeight] as? Int {
            kind = .photo
            let rotated = (5...8).contains(props[kCGImagePropertyOrientation] as? Int ?? 1)
            w = rotated ? height : width
            h = rotated ? width : height
            thumbnail = Self.image(file, size: 240)
            guard thumbnail != nil else { throw Notice("This image couldn’t be previewed.") }
        } else if type.conforms(to: .movie) {
            kind = .video
            let asset = AVURLAsset(url: file)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                throw Notice("This file has no readable video track.")
            }
            let size = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let bounds = CGRect(origin: .zero, size: size).applying(transform)
            guard let width = Int(exactly: bounds.width.rounded()),
                  let height = Int(exactly: bounds.height.rounded()) else {
                throw Notice("Invalid video dimensions.")
            }
            w = width
            h = height
            let rate = Double(try await track.load(.nominalFrameRate))
            fps = rate.isFinite && rate > 0 ? rate : nil
            let time = try await asset.load(.duration)
            guard time.seconds.isFinite, time.seconds > 0 else { throw Notice("Unsupported video duration.") }
            duration = time.seconds
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 240, height: 240)
            thumbnail = try? await generator.image(at: .zero).image
        } else {
            throw Notice("Select supported photos or videos. Unzip exports in Files first.")
        }
        guard w > 0, h > 0 else { throw Notice("Invalid file dimensions.") }
        let details = Details(kind: kind, width: w, height: h, bytes: bytes, format: ext.uppercased(), duration: duration, fps: fps)
        try Task.checkCancellation()
        let preview = thumbnail.flatMap(Self.jpegPreview)
        return Item(file: file, fingerprint: key, details: details, preview: preview, source: link)
    }

    private static func jpegPreview(_ image: CGImage) -> Data? {
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.78] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? buffer as Data : nil
    }

    // Only the on-screen preview and history thumbnail are downsampled.
    static func image(_ url: URL, size: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                    kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceThumbnailMaxPixelSize: size]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
    }
}

#if os(iOS)
@MainActor
final class MediaStore: ObservableObject {
    @Published var items = [Item]()
    @Published var records = [Record]()
    @Published var progress: String?
    @Published var message: String?
    @Published var historyIssue: String?
    @Published var saving = false
    @Published var exporting: [URL] = []
    @Published var showExport = false
    private var reader = MediaReader()
    private var discardAfterSaving = false
    private var job: Task<Void, Never>?
    private let history = URL.applicationSupportDirectory.appendingPathComponent("history.json")
    var busy: Bool { progress != nil || saving || showExport }

    init() {
        if let data = try? Data(contentsOf: history) {
            records = (try? JSONDecoder().decode([Record].self, from: data)) ?? []
        }
    }

    func stop() { job?.cancel() }

    func clearPreview() {
        stop()
        showExport = false
        items = []
        exporting = []
        message = nil
        if saving {
            discardAfterSaving = true
        } else if job == nil {
            reader = MediaReader()
        }
    }

    func load(files: [URL] = [], link: PostLink? = nil, token: String? = nil) {
        guard !busy else { return }
        clearPreview()
        guard files.count <= 50 else { message = "Choose up to 50 items at a time."; return }
        progress = "Preparing media…"
        job = Task {
            defer { progress = nil; job = nil }
            do {
                try Task.checkCancellation()
                var urls = files
                if let link, let token {
                    progress = "Finding your post…"
                    urls = try await InstagramAPI.sources(link, token: token)
                }
                var batch = [Item]()
                for (i, url) in urls.enumerated() {
                    try Task.checkCancellation()
                    progress = "Loading \(i + 1) of \(urls.count)…"
                    batch.append(try await reader.read(url, link: link?.url))
                }
                try Task.checkCancellation()
                items = batch
            } catch {
                await reader.reset()
                if !Task.isCancelled {
                    message = (error as? Notice)?.message ?? "Couldn’t load the selection. Check your connection, file format and available space."
                }
            }
        }
    }

    @discardableResult
    func persist() -> Bool {
        historyIssue = nil
        do {
            try FileManager.default.createDirectory(at: history.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: history, options: [.atomic, .completeFileProtection])
            var url = history
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            do { try url.setResourceValues(flags) } catch {
                historyIssue = "History was saved but could not be excluded from backup."
                message = historyIssue
            }
            return true
        } catch {
            historyIssue = "Photos are unaffected, but local history couldn’t be updated."
            message = historyIssue
            return false
        }
    }

    func clearHistory() {
        let previous = records
        records.removeAll()
        message = nil
        if !persist() { records = previous }
    }

    func save(_ chosen: [Item], toFiles: Bool, access: Access) {
        guard !busy, !chosen.isEmpty, access.status.allowed else { return }
        if toFiles {
            exporting = chosen.map(\.file)
            showExport = true
            return
        }
        let batch = SaveSelection.unique(chosen, saved: Set(records.map(\.id)))
        guard !batch.isEmpty else { message = "Already saved to Photos. Clear history to allow another copy."; return }
        saving = true
        message = nil
        Task {
            defer {
                saving = false
                if discardAfterSaving {
                    discardAfterSaving = false
                    clearPreview()
                }
            }
            let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard permission == .authorized || permission == .limited else {
                message = "Allow Add Photos Only in iOS Settings, or choose Files in the app’s settings."
                return
            }
            guard access.status.allowed, !discardAfterSaving else { return }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    for item in batch {
                        let request = PHAssetCreationRequest.forAsset()
                        request.addResource(with: item.details.kind == .photo ? .photo : .video, fileURL: item.file, options: nil)
                    }
                }
                let entries = batch.map { Record(id: $0.fingerprint, date: Date(), details: $0.details, preview: $0.preview, source: $0.source) }
                records.insert(contentsOf: entries, at: 0)
                records = Array(records.prefix(500))
                message = "Saved \(batch.count) to Photos." + (batch.count == chosen.count ? "" : " Skipped \(chosen.count - batch.count) duplicates.")
                persist()
            } catch {
                message = "Photos couldn’t save these originals. Check storage or choose Files to keep the source format."
            }
        }
    }
}
#endif
