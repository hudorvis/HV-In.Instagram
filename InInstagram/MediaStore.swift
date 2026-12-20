import Foundation
import Photos
import CryptoKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import UIKit
import SwiftUI

actor MediaReader {
    private let fm = FileManager.default
    private let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("InMedia", isDirectory: true)
    init() { try? FileManager.default.removeItem(at: scratch) }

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
            w = Int(bounds.width.rounded())
            h = Int(bounds.height.rounded())
            fps = Double(try await track.load(.nominalFrameRate))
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
        let preview = thumbnail.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.78) }
        return Item(file: file, fingerprint: key, details: details, preview: preview, source: link)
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

@MainActor
final class MediaStore: ObservableObject {
    @Published var items = [Item]()
    @Published var records = [Record]()
    @Published var progress: String?
    @Published var message: String?
    @Published var saving = false
    @Published var exporting: [URL] = []
    @Published var showExport = false
    private let reader = MediaReader()
    private var job: Task<Void, Never>?
    private let history = URL.applicationSupportDirectory.appendingPathComponent("history.json")
    var busy: Bool { progress != nil || saving }

    init() {
        if let data = try? Data(contentsOf: history) {
            records = (try? JSONDecoder().decode([Record].self, from: data)) ?? []
        }
    }

    func stop() { job?.cancel() }

    func clearPreview() {
        guard !busy else { return }
        items = []
        exporting = []
        message = nil
        progress = "Clearing preview…"
        Task { await reader.reset(); progress = nil }
    }

    func load(files: [URL] = [], link: PostLink? = nil, token: String? = nil) {
        guard !busy else { return }
        guard files.count <= 50 else { message = "Choose up to 50 items at a time."; return }
        progress = "Preparing media…"
        items = []
        message = nil
        job = Task {
            defer { progress = nil; job = nil }
            await reader.reset()
            do {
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

    func persist() {
        do {
            try FileManager.default.createDirectory(at: history.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: history, options: [.atomic, .completeFileProtection])
            var url = history
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try url.setResourceValues(flags)
        } catch {
            message = "Photos are unaffected, but local history couldn’t be updated."
        }
    }

    func clearHistory() {
        records.removeAll()
        persist()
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
            defer { saving = false }
            let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard permission == .authorized || permission == .limited else {
                message = "Allow Add Photos Only in iOS Settings, or choose Files in the app’s settings."
                return
            }
            guard access.status.allowed else { return }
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

