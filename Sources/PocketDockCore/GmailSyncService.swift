import Foundation

public struct GmailEmailContent: Sendable {
    public let messageId: String
    public let threadId: String
    public let subject: String
    public let sender: String
    public let receivedAt: Date
    public let htmlBody: String
    public let plainBody: String

    public init(
        messageId: String,
        threadId: String,
        subject: String,
        sender: String,
        receivedAt: Date,
        htmlBody: String,
        plainBody: String
    ) {
        self.messageId = messageId
        self.threadId = threadId
        self.subject = subject
        self.sender = sender
        self.receivedAt = receivedAt
        self.htmlBody = htmlBody
        self.plainBody = plainBody
    }
}

/// Syncs recent order/shipping emails from Gmail using incremental `historyId` after initial backfill.
public final class GmailSyncService: @unchecked Sendable {
    private let auth: GmailAuthManager
    private let store: OrderStore
    private let extractor: OrderExtractor
    private let session: URLSession
    private let historyKey = "gmail_history_id"

    public init(
        auth: GmailAuthManager,
        store: OrderStore,
        extractor: OrderExtractor = OrderExtractor(),
        session: URLSession = .shared
    ) {
        self.auth = auth
        self.store = store
        self.extractor = extractor
        self.session = session
    }

    /// Runs incremental sync across all connected Gmail accounts (or 45-day backfill on first sync).
    @discardableResult
    public func syncNow() async throws -> Int {
        let accounts = auth.accounts
        guard !accounts.isEmpty else { throw GmailAuthError.notSignedIn }

        var totalProcessed = 0
        for account in accounts {
            let token = try await auth.validAccessToken(forEmail: account.email)
            var messageIds: [String]
            let pendingHistoryId: String?

            if let historyId = account.historyId {
                let (ids, latestHistory) = try await fetchHistoryMessageIds(startHistoryId: historyId, token: token)
                // Also sweep recent 2-day delivered/OOD emails in case an earlier sync failed mid-batch.
                let (recentDeliveredIds, _) = try await backfillMessageIds(
                    days: 2,
                    token: token,
                    customQuery: "newer_than:2d (subject:(delivered OR \"out for delivery\" OR cancelled OR canceled) OR \"has been delivered\" OR \"was delivered\")"
                )
                messageIds = Array(Set(ids + recentDeliveredIds))
                pendingHistoryId = latestHistory
            } else {
                let (ids, latestHistory) = try await backfillMessageIds(days: 45, token: token)
                messageIds = ids
                pendingHistoryId = latestHistory
            }

            var fetched: [GmailEmailContent] = []
            for msgId in messageIds {
                if let content = try await fetchMessage(id: msgId, token: token) {
                    fetched.append(content)
                }
            }
            fetched.sort { $0.receivedAt < $1.receivedAt }

            for content in fetched {
                if let patch = await extractor.extract(from: content) {
                    try store.upsertOrder(patch: patch, source: .auto)
                    totalProcessed += 1
                }
            }

            if let pendingHistoryId {
                auth.updateHistoryId(pendingHistoryId, forEmail: account.email)
            }
        }
        return totalProcessed
    }

    // MARK: - Gmail REST Calls

    private func backfillMessageIds(days: Int, token: String, customQuery: String? = nil) async throws -> ([String], String?) {
        let query = customQuery ?? "newer_than:\(days)d subject:(order OR shipped OR shipping OR delivery OR delivered OR tracking OR dispatched OR \"out for delivery\" OR arriving OR cancelled OR canceled) -subject:(otp OR statement OR newsletter OR digest OR \"mutual fund\" OR \"sip \")"
        var allIds: [String] = []
        var pageToken: String? = nil

        for _ in 0..<3 {
            var comps = URLComponents(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages")!
            var items = [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "maxResults", value: "50")
            ]
            if let pageToken {
                items.append(URLQueryItem(name: "pageToken", value: pageToken))
            }
            comps.queryItems = items
            var req = URLRequest(url: comps.url!)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (data, resp) = try await session.data(for: req)
            struct ListResp: Decodable {
                struct MsgRef: Decodable { let id: String }
                let messages: [MsgRef]?
                let nextPageToken: String?
            }
            guard let list = try decodeGmailJSON(ListResp.self, from: data, response: resp) else { break }
            allIds.append(contentsOf: list.messages?.map(\.id) ?? [])
            if let next = list.nextPageToken {
                pageToken = next
            } else {
                break
            }
        }
        let profileHistory = try await fetchProfileHistoryId(token: token)
        return (allIds, profileHistory)
    }

    private func fetchProfileHistoryId(token: String) async throws -> String? {
        var req = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await session.data(for: req)
        struct Profile: Decodable { let historyId: String? }
        return try decodeGmailJSON(Profile.self, from: data, response: resp)?.historyId
    }

    private func fetchHistoryMessageIds(startHistoryId: String, token: String) async throws -> ([String], String?) {
        var comps = URLComponents(string: "https://gmail.googleapis.com/gmail/v1/users/me/history")!
        comps.queryItems = [
            URLQueryItem(name: "startHistoryId", value: startHistoryId),
            URLQueryItem(name: "historyTypes", value: "messageAdded")
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode == 404 {
            // History ID expired; reset with a fresh backfill.
            return try await backfillMessageIds(days: 30, token: token)
        }
        struct HistoryResp: Decodable {
            struct Record: Decodable {
                struct Added: Decodable {
                    struct Msg: Decodable { let id: String }
                    let message: Msg
                }
                let messagesAdded: [Added]?
            }
            let history: [Record]?
            let historyId: String?
        }
        guard let decoded = try decodeGmailJSON(HistoryResp.self, from: data, response: resp) else {
            return ([], nil)
        }
        let ids = decoded.history?.flatMap { $0.messagesAdded ?? [] }.map(\.message.id) ?? []
        return (Array(Set(ids)), decoded.historyId)
    }

    private struct GmailErrorEnvelope: Decodable {
        struct ErrBody: Decodable { let message: String? }
        let error: ErrBody?
    }

    private func decodeGmailJSON<T: Decodable>(
        _ type: T.Type,
        from data: Data,
        response: URLResponse,
        allow404: Bool = false
    ) throws -> T? {
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 404 && allow404 {
                return nil
            }
            guard (200..<300).contains(http.statusCode) else {
                let msg = (try? JSONDecoder().decode(GmailErrorEnvelope.self, from: data))?.error?.message
                    ?? "Gmail API returned HTTP \(http.statusCode)"
                throw NSError(domain: "GmailSyncService", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
            }
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func fetchMessage(id: String, token: String) async throws -> GmailEmailContent? {
        var req = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/\(id)?format=full")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await session.data(for: req)

        struct GmailMessage: Decodable {
            struct Part: Decodable {
                struct Body: Decodable { let data: String? }
                let mimeType: String?
                let body: Body?
                let parts: [Part]?
            }
            struct Header: Decodable { let name: String; let value: String }
            struct Payload: Decodable {
                let headers: [Header]?
                let mimeType: String?
                let body: Part.Body?
                let parts: [Part]?
            }
            let id: String
            let threadId: String
            let internalDate: String?
            let payload: Payload?
        }

        guard let msg = try decodeGmailJSON(GmailMessage.self, from: data, response: resp, allow404: true),
              let payload = msg.payload else {
            return nil
        }
        let headers = payload.headers ?? []
        let subject = headers.first(where: { $0.name.lowercased() == "subject" })?.value ?? ""
        let sender = headers.first(where: { $0.name.lowercased() == "from" })?.value ?? ""
        let ms = Double(msg.internalDate ?? "0") ?? 0
        let date = ms > 0 ? Date(timeIntervalSince1970: ms / 1000.0) : Date()

        var html = ""
        var plain = ""
        func walkParts(_ parts: [GmailMessage.Part]?) {
            for p in parts ?? [] {
                if p.mimeType == "text/html", let b64 = p.body?.data {
                    html += decodeBase64URL(b64)
                } else if p.mimeType == "text/plain", let b64 = p.body?.data {
                    plain += decodeBase64URL(b64)
                }
                walkParts(p.parts)
            }
        }
        if let rootData = payload.body?.data {
            let decoded = decodeBase64URL(rootData)
            if payload.mimeType == "text/html" { html = decoded } else { plain = decoded }
        }
        walkParts(payload.parts)

        return GmailEmailContent(
            messageId: msg.id,
            threadId: msg.threadId,
            subject: subject,
            sender: sender,
            receivedAt: date,
            htmlBody: html,
            plainBody: plain
        )
    }

    private func decodeBase64URL(_ str: String) -> String {
        var b64 = str.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
