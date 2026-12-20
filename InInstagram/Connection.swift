import SwiftUI
import AuthenticationServices
import CryptoKit

@MainActor
final class Connection: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published private(set) var token: String?
    @Published private(set) var busy = false
    @Published var error: String?
    private var session: ASWebAuthenticationSession?
    private var anchor: UIWindow?
    static var origin: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "HVLoginOrigin") as? String,
              value.range(of: #"^https://[a-zA-Z0-9.-]+$"#, options: .regularExpression) != nil else { return nil }
        return URL(string: value)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor ?? ASPresentationAnchor()
    }

    func disconnect() {
        session?.cancel()
        session = nil
        anchor = nil
        token = nil
        error = nil
    }

    func connect() {
        guard !busy, let origin = Self.origin else { return }
        let verifier = UUID().uuidString + UUID().uuidString
        let challenge = SHA256.hash(data: Data(verifier.utf8)).map { String(format: "%02x", $0) }.joined()
        let start = origin.appendingPathComponent("start").appending(queryItems: [URLQueryItem(name: "challenge", value: challenge)])
        anchor = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?.keyWindow
        guard anchor != nil else { error = "Open the app and retry sign-in."; return }
        busy = true
        error = nil
        let browser = ASWebAuthenticationSession(url: start, callbackURLScheme: "au.h-v.in.instagram") { [weak self] url, _ in
            Task { @MainActor in
                guard let self else { return }
                defer { self.busy = false; self.session = nil; self.anchor = nil }
                guard let url, url.host == "login",
                      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                      let code = query.first(where: { $0.name == "code" })?.value,
                      let proof = query.first(where: { $0.name == "proof" })?.value,
                      let state = query.first(where: { $0.name == "state" })?.value,
                      state.hasPrefix(challenge + ".") else {
                    self.error = "Sign-in cancelled or not authorised."
                    return
                }
                do {
                    var request = URLRequest(url: origin.appendingPathComponent("exchange"))
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONEncoder().encode(["code":code, "verifier":verifier, "state":state, "proof":proof])
                    let (data, response) = try await InstagramAPI.session.data(for: request)
                    struct Reply: Decodable { let access_token: String }
                    guard (response as? HTTPURLResponse)?.statusCode == 200,
                          let reply = try? JSONDecoder().decode(Reply.self, from: data), !reply.access_token.isEmpty else {
                        throw Notice("Sign-in failed.")
                    }
                    self.token = reply.access_token
                } catch {
                    self.error = "Instagram sign-in failed. Check the account permissions and try again."
                }
            }
        }
        browser.prefersEphemeralWebBrowserSession = true
        browser.presentationContextProvider = self
        session = browser
        if !browser.start() {
            session = nil
            anchor = nil
            busy = false
            error = "Couldn’t open Instagram sign-in."
        }
    }
}
