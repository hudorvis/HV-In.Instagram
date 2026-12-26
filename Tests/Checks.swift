import Foundation

@main struct Checks {
    static func main() async throws {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let end = t.addingTimeInterval(1_209_600)
        precondition(AccessStatus.checking.screen(at: t) == .checking)
        precondition(AccessStatus.ready.screen(at: t) == .home)
        precondition(!AccessStatus.ready.allowsMedia(at: t))
        precondition(AccessStatus.trial(end).screen(at: t) == .home)
        precondition(AccessStatus.trial(end).allowsMedia(at: t))
        precondition(AccessStatus.trial(end).screen(at: end) == .expired)
        precondition(!AccessStatus.trial(end).allowsMedia(at: end))
        precondition(AccessStatus.expired.screen(at: t) == .expired)
        precondition(!AccessStatus.expired.allowsMedia(at: t))
        precondition(AccessStatus.unlocked.screen(at: end) == .home)
        precondition(AccessStatus.unlocked.allowsMedia(at: end))
        for trial in [false, true] {
            for full in [false, true] {
                let first = StoreOptions(status: .ready, hasTrial: trial, hasFull: full)
                precondition(first.showsTrial && first.showsPurchase && first.showsRetry)
                precondition(first.canStartTrial == (trial && full))
                precondition((first.unavailableReason == nil) == (trial && full))
                for status in [AccessStatus.expired, .trial(end)] {
                    let options = StoreOptions(status: status, hasTrial: trial, hasFull: full)
                    precondition(options.showsPurchase && options.showsRetry && !options.showsTrial && !options.canStartTrial)
                    precondition(options.needsProducts == !full)
                }
                let paid = StoreOptions(status: .unlocked, hasTrial: trial, hasFull: full)
                precondition(!paid.needsProducts && !paid.showsTrial && !paid.showsPurchase && !paid.showsRetry)
            }
        }
        print("Launch screens, trial boundaries and purchase visibility with missing products passed.")
        precondition(AccessStatus.resolve(unlocked: false, start: nil, now: t) == .ready)
        precondition(AccessStatus.resolve(unlocked: false, start: t, now: t) == .trial(end))
        precondition(AccessStatus.resolve(unlocked: false, start: t, now: end.addingTimeInterval(-1)) == .trial(end))
        precondition(AccessStatus.resolve(unlocked: false, start: t, now: end) == .expired)
        precondition(AccessStatus.resolve(unlocked: false, start: t, now: end.addingTimeInterval(100)) == .expired)
        precondition(AccessStatus.resolve(unlocked: true, start: t, now: end) == .unlocked)
        precondition(AccessStatus.resolve(unlocked: true, start: nil, now: t) == .unlocked)
        precondition(PostLink("https://www.instagram.com/user/reel/Ab_c-9/?igsh=track")?.url.absoluteString == "https://www.instagram.com/reel/Ab_c-9/")
        precondition(PostLink("https://instagram.com/p/Ab_c-9/")?.code == "Ab_c-9")
        for bad in ["https://instagram.com.evil.org/p/A", "https://instagram.com@evil.org/p/B", "https://instagram.com/stories/user/5", "http://instagram.com/p/B", "https://instagram.com/p/", "https://instagram.com/share/reel/ABC", "https://instagram.com/a%20b/p/ABC"] {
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
        let post = PostLink("https://www.instagram.com/p/ABC/")!
        let photo = URL(string: "https://scontent.cdninstagram.com/a.jpg")!
        let video = URL(string: "https://cdn.fbcdn.net/b.mp4")!
        let paging = GraphPage.Paging(cursors: .init(after: "next"), next: "https://example.org")
        let requests = try await InstagramAPI.resolve(post) { path, _, after in
            if path == "me/media" {
                if after == nil { return GraphPage(data: [], paging: paging) }
                precondition(after == "next")
                return GraphPage(data: [.init(id: "12", permalink: post.url.absoluteString, media_type: "CAROUSEL_ALBUM", media_url: nil)], paging: nil)
            }
            precondition(path == "12/children")
            return GraphPage(data: [.init(id: "10", permalink: nil, media_type: "IMAGE", media_url: photo),
                                    .init(id: "11", permalink: nil, media_type: "VIDEO", media_url: video)], paging: nil)
        }
        precondition(requests == [photo, video])
        for unsafe in ["https://example.org/other", "https://fbcdn.net.evil.org/movie", "http://cdninstagram.com/media"] {
            do {
                _ = try await InstagramAPI.resolve(post) { _, _, _ in
                    GraphPage(data: [.init(id: "2", permalink: post.url.absoluteString, media_type: "IMAGE", media_url: URL(string: unsafe))], paging: nil)
                }
                preconditionFailure("Untrusted media URL")
            } catch is Notice {}
        }
        do {
            _ = try await InstagramAPI.resolve(post) { path, _, _ in
                if path == "me/media" {
                    return GraphPage(data: [.init(id: "12", permalink: post.url.absoluteString,
                                                  media_type: "CAROUSEL_ALBUM", media_url: nil)], paging: nil)
                }
                return GraphPage(data: [.init(id: "10", permalink: nil, media_type: "IMAGE", media_url: photo)],
                                 paging: paging)
            }
            preconditionFailure("Repeated child cursor should reject an incomplete carousel")
        } catch is Notice {}
        print("Carousel order, page cursors and CDN restrictions passed.")
        print("Trial, restore-date policy, links, geometry, filters and duplicates passed.")
    }
}
