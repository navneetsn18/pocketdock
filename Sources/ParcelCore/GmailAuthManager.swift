import AppKit
import CryptoKit
import Foundation
import Network

public enum GmailAuthError: Error, LocalizedError {
    case missingClientId
    case invalidCallback
    case tokenExchangeFailed(String)
    case notSignedIn

    public var errorDescription: String? {
        switch self {
        case .missingClientId: return "Google OAuth Client ID is not configured."
        case .invalidCallback: return "Did not receive a valid OAuth authorization code."
        case .tokenExchangeFailed(let msg): return "OAuth token exchange failed: \(msg)"
        case .notSignedIn: return "Not signed in to Gmail."
        }
    }
}

public struct GmailTokenBundle: Codable, Sendable {
    public var accessToken: String
    public var refreshToken: String?
    public var expiresAt: Date
}

/// Desktop OAuth 2.0 + PKCE manager using a local loopback redirect (`http://127.0.0.1:<port>/callback`).
/// Note: Publish the Google Cloud OAuth consent screen to "In Production" for personal use
/// so refresh tokens do not expire after 7 days.
public final class GmailAuthManager: @unchecked Sendable {
    private let clientIdKey = "google_oauth_client_id"
    private let clientSecretKey = "google_oauth_client_secret"
    private let tokenKey = "google_oauth_tokens"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
        loadEnvCredentialsIfNeeded()
    }

    public var clientId: String? {
        get { KeychainStore.load(account: clientIdKey) ?? ProcessInfo.processInfo.environment["GOOGLE_CLIENT_ID"] }
        set {
            if let newValue, !newValue.isEmpty {
                try? KeychainStore.save(newValue, account: clientIdKey)
            } else {
                KeychainStore.delete(account: clientIdKey)
            }
        }
    }

    public var clientSecret: String? {
        get { KeychainStore.load(account: clientSecretKey) ?? ProcessInfo.processInfo.environment["GOOGLE_CLIENT_SECRET"] }
        set {
            if let newValue, !newValue.isEmpty {
                try? KeychainStore.save(newValue, account: clientSecretKey)
            } else {
                KeychainStore.delete(account: clientSecretKey)
            }
        }
    }

    private func loadEnvCredentialsIfNeeded() {
        let candidates = [
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".env"),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(".env"),
            Bundle.main.resourceURL?.appendingPathComponent(".env")
        ].compactMap { $0 }

        for url in candidates {
            guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in content.components(separatedBy: .newlines) {
                let parts = line.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                guard parts.count == 2 else { continue }
                if parts[0] == "GOOGLE_CLIENT_ID", !parts[1].isEmpty {
                    try? KeychainStore.save(parts[1], account: clientIdKey)
                } else if parts[0] == "GOOGLE_CLIENT_SECRET", !parts[1].isEmpty {
                    try? KeychainStore.save(parts[1], account: clientSecretKey)
                }
            }
            break
        }
    }

    public var isSignedIn: Bool {
        loadTokens() != nil
    }

    public func signOut() {
        KeychainStore.delete(account: tokenKey)
    }

    public func validAccessToken() async throws -> String {
        guard var bundle = loadTokens() else { throw GmailAuthError.notSignedIn }
        if bundle.expiresAt.timeIntervalSinceNow > 60 {
            return bundle.accessToken
        }
        guard let refreshToken = bundle.refreshToken, let clientId else {
            throw GmailAuthError.notSignedIn
        }
        let refreshed = try await refreshAccessToken(refreshToken: refreshToken, clientId: clientId)
        bundle.accessToken = refreshed.accessToken
        bundle.expiresAt = refreshed.expiresAt
        saveTokens(bundle)
        return bundle.accessToken
    }

    public func signIn() async throws -> GmailTokenBundle {
        guard let clientId, !clientId.isEmpty else {
            throw GmailAuthError.missingClientId
        }
        let verifier = generateCodeVerifier()
        let challenge = generateCodeChallenge(from: verifier)
        let state = UUID().uuidString

        let (port, codeFuture) = try await startLoopbackServer(expectedState: state)
        let redirectURI = "http://127.0.0.1:\(port)/callback"

        var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/gmail.readonly"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "state", value: state)
        ]

        if let url = comps.url {
            _ = await MainActor.run {
                NSWorkspace.shared.open(url)
            }
        }

        let authCode = try await codeFuture.value
        let bundle = try await exchangeCode(
            code: authCode,
            verifier: verifier,
            clientId: clientId,
            redirectURI: redirectURI
        )
        saveTokens(bundle)
        return bundle
    }

    // MARK: - Token Exchange

    private func exchangeCode(code: String, verifier: String, clientId: String, redirectURI: String) async throws -> GmailTokenBundle {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = [
            "client_id": clientId,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI
        ]
        if let clientSecret, !clientSecret.isEmpty {
            body["client_secret"] = clientSecret
        }
        req.httpBody = formEncode(body)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw GmailAuthError.tokenExchangeFailed(String(data: data, encoding: .utf8) ?? "HTTP error")
        }
        return try parseTokenResponse(data, existingRefreshToken: nil)
    }

    private func refreshAccessToken(refreshToken: String, clientId: String) async throws -> GmailTokenBundle {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = [
            "client_id": clientId,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token"
        ]
        if let clientSecret, !clientSecret.isEmpty {
            body["client_secret"] = clientSecret
        }
        req.httpBody = formEncode(body)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw GmailAuthError.tokenExchangeFailed(String(data: data, encoding: .utf8) ?? "HTTP refresh error")
        }
        return try parseTokenResponse(data, existingRefreshToken: refreshToken)
    }

    private func parseTokenResponse(_ data: Data, existingRefreshToken: String?) throws -> GmailTokenBundle {
        struct TokenJSON: Decodable {
            let access_token: String
            let expires_in: Double
            let refresh_token: String?
        }
        let decoded = try JSONDecoder().decode(TokenJSON.self, from: data)
        return GmailTokenBundle(
            accessToken: decoded.access_token,
            refreshToken: decoded.refresh_token ?? existingRefreshToken,
            expiresAt: Date().addingTimeInterval(decoded.expires_in)
        )
    }

    // MARK: - Loopback HTTP Server

    private func startLoopbackServer(expectedState: String) async throws -> (UInt16, Task<String, Error>) {
        let listener = try NWListener(using: .tcp, on: .any)
        let queue = DispatchQueue(label: "com.parcel.oauth.loopback")

        let port = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let p = listener.port?.rawValue {
                        cont.resume(returning: p)
                    }
                case .failed(let err):
                    cont.resume(throwing: err)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }

        let stateLock = NSLock()
        let codeTask = Task<String, Error> {
            try await withCheckedThrowingContinuation { cont in
                final class Box: @unchecked Sendable { var resumed = false }
                let box = Box()
                listener.newConnectionHandler = { conn in
                    conn.start(queue: queue)
                    conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                        stateLock.lock()
                        let alreadyResumed = box.resumed
                        stateLock.unlock()
                        guard !alreadyResumed, let data, let reqStr = String(data: data, encoding: .utf8),
                              let firstLine = reqStr.components(separatedBy: "\r\n").first else {
                            return
                        }
                        let parts = firstLine.split(separator: " ")
                        guard parts.count >= 2,
                              let comps = URLComponents(string: "http://127.0.0.1" + parts[1]),
                              let code = comps.queryItems?.first(where: { $0.name == "code" })?.value,
                              let state = comps.queryItems?.first(where: { $0.name == "state" })?.value,
                              state == expectedState else {
                            return
                        }
                        stateLock.lock()
                        box.resumed = true
                        stateLock.unlock()
                        let html = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n\r\n<html><body style='font-family:-apple-system,sans-serif;padding:40px;text-align:center;'><h2>Parcel Connected to Gmail</h2><p>You can close this tab and return to the menu bar app.</p></body></html>"
                        conn.send(content: Data(html.utf8), completion: .contentProcessed { _ in
                            conn.cancel()
                            listener.cancel()
                        })
                        cont.resume(returning: code)
                    }
                }
            }
        }
        return (port, codeTask)
    }

    // MARK: - Helpers

    private func loadTokens() -> GmailTokenBundle? {
        guard let str = KeychainStore.load(account: tokenKey),
              let data = str.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(GmailTokenBundle.self, from: data)
    }

    private func saveTokens(_ bundle: GmailTokenBundle) {
        if let data = try? JSONEncoder().encode(bundle),
           let str = String(data: data, encoding: .utf8) {
            try? KeychainStore.save(str, account: tokenKey)
        }
    }

    private func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func generateCodeChallenge(from verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func formEncode(_ dict: [String: String]) -> Data {
        let pairs = dict.map { key, val in
            let k = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
            let v = val.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? val
            return "\(k)=\(v)"
        }
        return Data(pairs.joined(separator: "&").utf8)
    }
}
