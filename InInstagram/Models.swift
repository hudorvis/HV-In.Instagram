import Foundation

enum AccessStatus: Equatable {
    case checking, ready, trial(Date), expired, unlocked

    static func resolve(unlocked: Bool, start: Date?, now: Date) -> Self {
        if unlocked { return .unlocked }
        guard let start else { return .ready }
        let end = start.addingTimeInterval(14 * 86400)
        return now < end ? .trial(end) : .expired
    }

    var allowed: Bool { allowsMedia(at: Date()) }

    enum Screen: Equatable { case checking, home, expired }

    func screen(at now: Date) -> Screen {
        switch self {
        case .checking: return .checking
        case .ready, .unlocked: return .home
        case .trial(let end): return now < end ? .home : .expired
        case .expired: return .expired
        }
    }

    // Home is visible before activation. Only verified access enables media operations.
    func allowsMedia(at now: Date) -> Bool {
        switch self {
        case .unlocked: return true
        case .trial(let end): return now < end
        default: return false
        }
    }
}

struct StoreOptions {
    let status: AccessStatus
    let hasTrial: Bool
    let hasFull: Bool

    var showsTrial: Bool { status == .ready }
    var showsPurchase: Bool { status != .unlocked && status != .checking }
    var showsRetry: Bool { showsPurchase }
    var canStartTrial: Bool { showsTrial && hasTrial && hasFull }
    var needsProducts: Bool { showsPurchase && (!hasFull || (showsTrial && !hasTrial)) }

    var unavailableReason: String? {
        guard needsProducts else { return nil }
        if !hasFull && showsTrial && !hasTrial {
            return "The App Store hasn’t returned the trial or purchase price. Please retry."
        }
        if !hasFull {
            return showsTrial
                ? "The purchase price is unavailable. We need to show it before you start the free trial."
                : "The App Store hasn’t returned the price. Tap Purchase App to check again."
        }
        return "The free trial is unavailable from the App Store. You can retry or purchase the app."
    }
}

struct PostLink: Equatable {
    let code: String
    let url: URL

    init?(_ input: String) {
        guard let url = URL(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https",
              ["instagram.com", "www.instagram.com", "m.instagram.com"].contains(url.host?.lowercased() ?? ""),
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard (2...3).contains(parts.count),
              parts.count == 2 || (parts[0].lowercased() != "share" &&
                  parts[0].range(of: #"^[A-Za-z0-9_.]{1,30}$"#, options: .regularExpression) != nil),
              ["p", "reel", "reels", "tv"].contains(parts[parts.count-2]),
              let value = parts.last,
              value.range(of: "^[a-zA-Z0-9_-]{1,64}$", options: .regularExpression) != nil,
              let clean = URL(string: "https://www.instagram.com/\(parts[parts.count-2])/\(value)/") else { return nil }
        code = value
        self.url = clean
    }
}

enum MediaKind: String, Codable {
    case photo = "Photo"
    case video = "Video"
}

enum Filter: String, CaseIterable, Identifiable {
    case all = "All Media", photos = "Photos", videos = "Videos"
    var id: String { rawValue }
    func includes(_ kind: MediaKind) -> Bool {
        self == .all || (self == .photos && kind == .photo) || (self == .videos && kind == .video)
    }
}

struct Details: Codable {
    let kind: MediaKind
    let width: Int
    let height: Int
    let bytes: Int64
    let format: String
    let duration: Double?
    let fps: Double?

    var orientation: String {
        width == height ? "Square" : (width > height ? "Landscape" : "Portrait")
    }
    var ratio: String {
        var a = width, b = height
        while b > 0 { (a, b) = (b, a % b) }
        return "\(width / max(a, 1)):\(height / max(a, 1))"
    }
    var summary: String {
        "\(width) × \(height)  ·  \(orientation)  ·  \(ratio)"
    }
    var info: String {
        var parts = [format, ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)]
        if let duration, duration >= 0, let s = Int(exactly: duration.rounded()) {
            parts.append("\(s / 60)" + String(format: ":%02d", s % 60))
        }
        if let fps, fps > 0 { parts.append(String(format: "%.2f fps", fps)) }
        return parts.joined(separator: "  ·  ")
    }
}

struct Item: Identifiable {
    let id = UUID()
    let file: URL
    let fingerprint: String
    let details: Details
    let preview: Data?
    let source: URL?
}

struct Record: Codable, Identifiable {
    let id: String
    let date: Date
    let details: Details
    let preview: Data?
    let source: URL?
}

struct Notice: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum SaveSelection {
    static func unique(_ items: [Item], saved: Set<String>) -> [Item] {
        var known = saved
        return items.filter { known.insert($0.fingerprint).inserted }
    }
}

