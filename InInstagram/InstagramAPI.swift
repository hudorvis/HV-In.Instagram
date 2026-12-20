import Foundation

struct GraphPage: Decodable {
    struct Paging: Decodable {
        struct Cursors: Decodable { let after: String? }
        let cursors: Cursors?
        let next: String?
    }
    struct Entry: Decodable {
        let id: String
        let permalink: String?
        let media_type: String?
        let media_url: URL?
    }
    let data: [Entry]
    let paging: Paging?
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum InstagramAPI {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func page(_ path: String, fields: String, after: String?, token: String) async throws -> GraphPage {
        let version = Bundle.main.object(forInfoDictionaryKey: "HVGraphVersion") as? String ?? "v24.0"
        guard version.range(of: #"^v[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
              var components = URLComponents(string: "https://graph.instagram.com/\(version)/\(path)") else {
            throw Notice("Check the Instagram API version in the build settings.")
        }
        var items = [URLQueryItem(name: "fields", value: fields), URLQueryItem(name: "limit", value: "50")]
        if let after { items.append(URLQueryItem(name: "after", value: after)) }
        components.queryItems = items
        guard let url = components.url else { throw Notice("Couldn’t prepare the media request.") }
        var request = URLRequest(url: url)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            if (response as? HTTPURLResponse)?.statusCode == 429 {
                throw Notice("Instagram has paused requests. Try again later.")
            }
            throw Notice("Instagram couldn’t return your media. Reconnect your professional account in Settings and check access.")
        }
        return try JSONDecoder().decode(GraphPage.self, from: data)
    }

    static func sources(_ link: PostLink, token: String) async throws -> [URL] {
        try await resolve(link) { path, fields, cursor in
            try await page(path, fields: fields, after: cursor, token: token)
        }
    }

    static func resolve(_ link: PostLink, fetch: (String, String, String?) async throws -> GraphPage) async throws -> [URL] {
        var cursor: String?
        for _ in 0..<20 {
            try Task.checkCancellation()
            let posts = try await fetch("me/media", "id,permalink,media_type,media_url", cursor)
            if let match = posts.data.first(where: { PostLink($0.permalink ?? "")?.code == link.code }) {
                var media = [match]
                if match.media_type == "CAROUSEL_ALBUM" {
                    guard !match.id.isEmpty, match.id.allSatisfy(\.isNumber) else { throw Notice("Invalid carousel identifier.") }
                    media = []
                    var childCursor: String?
                    for number in 0..<10 {
                        let children = try await fetch("\(match.id)/children", "id,media_type,media_url", childCursor)
                        media += children.data
                        guard children.paging?.next != nil else { break }
                        guard number < 9, let after = children.paging?.cursors?.after, after != childCursor else {
                            throw Notice("Instagram returned an incomplete carousel.")
                        }
                        childCursor = after
                    }
                }
                guard !media.isEmpty, media.count <= 50 else { throw Notice("This post has no supported media or exceeds the 50-item limit.") }
                return try media.map { entry in
                    guard let url = entry.media_url, url.scheme == "https", url.user == nil,
                          url.password == nil, url.port == nil,
                          let host = url.host?.lowercased(),
                          ["cdninstagram.com", "fbcdn.net", "instagram.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) else {
                        throw Notice("Instagram didn’t supply a supported media file for every item. Try an export from Files.")
                    }
                    return url
                }
            }
            guard posts.paging?.next != nil, let next = posts.paging?.cursors?.after, next != cursor else { break }
            cursor = next
        }
        throw Notice("No match in the first 20 pages of this account’s posts. Check the account and link, or import your exported files.")
    }
}
