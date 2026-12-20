import Foundation

@main struct Checks {
    static func main() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let end = t.addingTimeInterval(1_209_600)
        precondition(AccessStatus.resolve(unlocked: false, start: nil, now: t) == .ready)
        precondition(AccessStatus.resolve(unlocked: false, start: t, now: t) == .trial(end))
        precondition(AccessStatus.resolve(unlocked: false, start: t, now: end.addingTimeInterval(-1)) == .trial(end))
        precondition(AccessStatus.resolve(unlocked: false, start: t, now: end) == .expired)
        precondition(AccessStatus.resolve(unlocked: false, start: t, now: end.addingTimeInterval(100)) == .expired)
        precondition(AccessStatus.resolve(unlocked: true, start: t, now: end) == .unlocked)
        precondition(AccessStatus.resolve(unlocked: true, start: nil, now: t) == .unlocked)
        precondition(PostLink("https://www.instagram.com/user/reel/Ab_c-9/?igsh=track")?.url.absoluteString == "https://www.instagram.com/reel/Ab_c-9/")
        precondition(PostLink("https://instagram.com/p/Ab_c-9/")?.code == "Ab_c-9")
        for bad in ["https://instagram.com.evil.org/p/A", "https://instagram.com@evil.org/p/B", "https://instagram.com/stories/user/5", "http://instagram.com/p/B", "https://instagram.com/p/"] {
            precondition(PostLink(bad) == nil)
        }
        let d = Details(kind: .photo, width: 1080, height: 1350, bytes: 9, format: "JPEG", duration: nil, fps: nil)
        precondition(d.orientation == "Portrait" && d.ratio == "4:5")
        precondition(Filter.photos.includes(.photo) && !Filter.videos.includes(.photo))
        func item(_ id: String) -> Item {
            Item(file: URL(fileURLWithPath: "/tmp/check"), fingerprint: id, details: d, preview: nil, source: nil)
        }
        let picked = SaveSelection.unique([item("a"),item("b"),item("b")], saved: ["a"])
        precondition(picked.map(\.fingerprint) == ["b"])
        print("Trial, restore-date policy, links, geometry, filters and duplicates passed.")
    }
}
