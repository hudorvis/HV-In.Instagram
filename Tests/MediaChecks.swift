import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import CryptoKit

// Build EXIF fixtures locally so CI exercises the same file reader as the app.
@main
struct MediaChecks {
    static func fixture(at url: URL, width: Int, height: Int, orientation: Int) throws {
        let space = CGColorSpaceCreateDeviceRGB()
        let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                               bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        bitmap.setFillColor(red: 0.2, green: 0.8, blue: 0.45, alpha: 1)
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, bitmap.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        precondition(CGImageDestinationFinalize(dest))
    }

    static func main() async throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        let reader = MediaReader()
        for (w, h, exif, direction, ratio) in [(1920,1080,1,"Landscape","16:9"),
                                              (1080,1350,1,"Portrait","4:5"),
                                              (1080,1080,1,"Square","1:1"),
                                              (1920,1080,6,"Portrait","9:16"),
                                              (1080,1920,8,"Landscape","16:9")] {
            let url = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
            try fixture(at: url, width: w, height: h, orientation: exif)
            let original = try Data(contentsOf: url)
            let item = try await reader.read(url, link: nil)
            precondition(item.details.width == (exif >= 5 ? h : w))
            precondition(item.details.height == (exif >= 5 ? w : h))
            precondition(item.details.orientation == direction && item.details.ratio == ratio)
            precondition(item.details.bytes == Int64(original.count))
            precondition(item.fingerprint == SHA256.hash(data: original).map { String(format: "%02x", $0) }.joined())
            let thumb = CGImageSourceCreateWithData(item.preview! as CFData, nil)!
            let image = CGImageSourceCreateImageAtIndex(thumb, 0, nil)!
            precondition(max(image.width, image.height) <= 240)
            precondition((image.width > image.height) == (direction == "Landscape"))
            let other = MediaReader()
            let copy = try await other.read(url, link: nil)
            await other.reset()
            precondition(!fm.fileExists(atPath: copy.file.path))
            let staged = try Data(contentsOf: item.file)
            precondition(staged == original && item.file != url)
            await reader.reset()
            precondition(!fm.fileExists(atPath: item.file.path) && fm.fileExists(atPath: url.path))
        }
        // Five solid blue H.264 frames at 25 fps with a 90-degree track transform.
        let fixtureData = try Data(contentsOf: URL(fileURLWithPath: "Tests/rotated.mp4.base64"))
        let movie = Data(base64Encoded: fixtureData, options: .ignoreUnknownCharacters)!
        let movieURL = directory.appendingPathComponent("video.mp4")
        try movie.write(to: movieURL)
        let video = try await reader.read(movieURL, link: nil)
        precondition(video.details.kind == .video && video.details.orientation == "Portrait")
        precondition(video.details.width == 360 && video.details.height == 640 && video.details.ratio == "9:16")
        precondition(abs((video.details.fps ?? 0) - 25) < 0.01)
        let stagedVideo = try Data(contentsOf: video.file)
        precondition(stagedVideo == movie)
        print("Rotated H.264 display dimensions, frame rate and original video bytes passed.")
        print("Original JPEG bytes, fingerprints, EXIF rotation, thumbnail sizes and independent cleanup passed.")
    }
}
