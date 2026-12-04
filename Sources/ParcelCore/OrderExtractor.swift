import Foundation

/// 3-Stage Hybrid Order Extractor:
/// 1) Schema.org JSON-LD (`Order` / `ParcelDelivery`)
/// 2) Deterministic courier AWB, Order ID, Amazon URL & status heuristics
/// 3) Optional local Ollama LLM JSON fallback for unstructured indie shop emails
public final class OrderExtractor: @unchecked Sendable {
    private let ollamaURL: URL?
    private let ollamaModel: String
    private let session: URLSession

    public init(
        ollamaURL: URL? = URL(string: "http://127.0.0.1:11434/api/generate"),
        ollamaModel: String = "llama3.2:3b",
        session: URLSession = .shared
    ) {
        self.ollamaURL = ollamaURL
        self.ollamaModel = ollamaModel
        self.session = session
    }

    public func extract(from email: GmailEmailContent) async -> OrderPatch? {
        let text = stripHTML(email.htmlBody.isEmpty ? email.plainBody : email.htmlBody)
        let combined = email.subject + "\n" + text

        // Quick relevance gate so newsletters/spam are skipped.
        guard isOrderRelated(subject: email.subject, body: text) else {
            return nil
        }

        // Stage 1: Schema.org JSON-LD
        let schemaPatch = parseSchemaOrg(html: email.htmlBody)
        var patch = schemaPatch ?? OrderPatch()
        var confidence = (patch.orderNumber != nil || patch.trackingNumber != nil) ? 0.96 : 0.72

        // Stage 2: Deterministic Regex & Heuristics
        let (detectedCarrier, detectedTracking) = detectCarrierAndTracking(in: combined)
        if patch.carrier == nil { patch.carrier = detectedCarrier }
        if patch.trackingNumber == nil { patch.trackingNumber = detectedTracking }
        if patch.orderNumber == nil { patch.orderNumber = detectOrderNumber(in: combined) }
        if patch.trackingURL == nil { patch.trackingURL = detectTrackingURL(in: email.htmlBody + "\n" + email.plainBody) }
        if patch.merchant == nil { patch.merchant = extractMerchantName(from: email.sender) }
        if patch.status == nil { patch.status = inferStatus(from: combined, hasTracking: patch.trackingNumber != nil) }
        if patch.etaText == nil { patch.etaText = inferETA(from: combined, status: patch.status) }

        // Stage 3: Local LLM Fallback if itemName or key fields are missing
        if patch.itemName == nil || (patch.orderNumber == nil && patch.trackingNumber == nil) {
            if let llm = await extractWithOllama(subject: email.subject, sender: email.sender, text: text) {
                if patch.itemName == nil { patch.itemName = llm.itemName }
                if patch.merchant == nil { patch.merchant = llm.merchant }
                if patch.orderNumber == nil { patch.orderNumber = llm.orderNumber }
                if patch.carrier == nil { patch.carrier = llm.carrier }
                if patch.trackingNumber == nil { patch.trackingNumber = llm.trackingNumber }
                if patch.etaText == nil { patch.etaText = llm.etaText }
                confidence = max(confidence, 0.88)
            }
        }

        // Strict relevance gate: drop emails with neither Schema.org nor order/tracking ID,
        // unless it's clearly a new order confirmation from a store.
        let isExplicitOrderConfirm = email.subject.lowercased().contains("order") &&
            (email.subject.lowercased().contains("confirm") || email.subject.lowercased().contains("placed"))
        if schemaPatch == nil && (patch.trackingNumber ?? "").isEmpty && (patch.orderNumber ?? "").isEmpty && !isExplicitOrderConfirm {
            return nil
        }

        if patch.itemName == nil {
            patch.itemName = extractItemFromBody(text)
                ?? cleanItemFromSubject(email.subject)
                ?? "\(patch.merchant ?? "Store") Order"
        }

        if patch.trackingNumber != nil {
            confidence = max(confidence, 0.92)
        }

        patch.confidence = confidence
        patch.email = OrderEmailRecord(
            gmailMessageId: email.messageId,
            gmailThreadId: email.threadId,
            orderId: "",
            subject: email.subject,
            sender: email.sender,
            receivedAt: email.receivedAt,
            extractedStage: (patch.status ?? .ordered).displayTitle
        )
        return patch
    }

    // MARK: - Stage 1: Schema.org JSON-LD

    public func parseSchemaOrg(html: String) -> OrderPatch? {
        guard !html.isEmpty else { return nil }
        let pattern = #"<script[^>]*type=["']application/ld\+json["'][^>]*>([\s\S]*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(html.startIndex..., in: html)

        for match in regex.matches(in: html, range: range) {
            guard let r = Range(match.range(at: 1), in: html) else { continue }
            let jsonText = String(html[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = jsonText.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) else { continue }

            let dicts: [[String: Any]]
            if let arr = obj as? [[String: Any]] { dicts = arr }
            else if let d = obj as? [String: Any] { dicts = [d] }
            else { continue }

            for d in dicts {
                let typeStr = (d["@type"] as? String ?? "").lowercased()
                if typeStr.contains("parceldelivery") || typeStr.contains("order") {
                    var patch = OrderPatch()
                    patch.orderNumber = (d["orderNumber"] as? String)
                        ?? ((d["partOfOrder"] as? [String: Any])?["orderNumber"] as? String)
                    patch.trackingNumber = d["trackingNumber"] as? String
                    patch.trackingURL = d["trackingUrl"] as? String
                    patch.carrier = (d["carrier"] as? [String: Any])?["name"] as? String
                    patch.merchant = (d["merchant"] as? [String: Any])?["name"] as? String
                    if let item = (d["itemShipped"] as? [String: Any])?["name"] as? String {
                        patch.itemName = item
                    } else if let offers = d["acceptedOffer"] as? [[String: Any]],
                              let first = offers.first,
                              let item = (first["itemOffered"] as? [String: Any])?["name"] as? String {
                        patch.itemName = item
                    }
                    if let statusURL = d["deliveryStatus"] as? String ?? d["orderStatus"] as? String,
                       let mapped = mapSchemaStatus(statusURL) {
                        patch.status = mapped
                    }
                    return patch
                }
            }
        }
        return nil
    }

    private func mapSchemaStatus(_ raw: String) -> OrderStatus? {
        let lower = raw.lowercased()
        if lower.contains("cancel") { return .cancelled }
        if lower.contains("delivered") { return .delivered }
        if lower.contains("outfordelivery") || lower.contains("out_for_delivery") { return .outForDelivery }
        if lower.contains("intransit") || lower.contains("pickupavailable") || lower.contains("shipped") { return .inTransit }
        return nil
    }

    // MARK: - Stage 2: Carrier & Order Regexes

    public func detectCarrierAndTracking(in text: String) -> (String?, String?) {
        let lower = text.lowercased()

        // Amazon Logistics (TBA...)
        if let tba = firstMatch(in: text, pattern: #"\b(TBA[0-9]{9,14})\b"#) {
            return ("Amazon Logistics", tba)
        }
        // UPS (1Z...)
        if let ups = firstMatch(in: text, pattern: #"\b(1Z[0-9A-Z]{16})\b"#) {
            return ("UPS", ups)
        }
        // Shadowfax (SFX...)
        if let sfx = firstMatch(in: text, pattern: #"\b(SFX[0-9A-Z]{7,14})\b"#) {
            return ("Shadowfax", sfx)
        }
        // BlueDart (explicit context + 10-11 digit AWB)
        if lower.contains("bluedart") || lower.contains("blue dart") {
            if let awb = firstMatch(in: text, pattern: #"(?:awb|waybill|tracking(?:\s*(?:id|no|number|#))?)[:\s#-]*([0-9]{10,12})\b"#) {
                return ("BlueDart", awb)
            }
            return ("BlueDart", nil)
        }
        // Delhivery (12-18 digit AWB with context)
        if lower.contains("delhivery") {
            if let awb = firstMatch(in: text, pattern: #"(?:awb|waybill|tracking(?:\s*(?:id|no|number|#))?)[:\s#-]*([0-9]{12,18})\b"#) {
                return ("Delhivery", awb)
            }
            return ("Delhivery", nil)
        }
        // Shadowfax without SFX prefix
        if lower.contains("shadowfax") {
            if let awb = firstMatch(in: text, pattern: #"(?:awb|tracking(?:\s*(?:id|no|number|#))?)[:\s#-]*([A-Z0-9]{8,16})\b"#) {
                return ("Shadowfax", awb)
            }
            return ("Shadowfax", nil)
        }
        // DHL Express (10 digits with DHL context)
        if lower.contains("dhl") {
            if let awb = firstMatch(in: text, pattern: #"(?:waybill|tracking(?:\s*(?:id|no|number|#))?)[:\s#-]*([0-9]{10})\b"#) {
                return ("DHL", awb)
            }
            return ("DHL", nil)
        }
        // FedEx (12 or 15 digits with FedEx context)
        if lower.contains("fedex") {
            if let awb = firstMatch(in: text, pattern: #"(?:tracking(?:\s*(?:id|no|number|#))?)[:\s#-]*([0-9]{12}|[0-9]{15})\b"#) {
                return ("FedEx", awb)
            }
            return ("FedEx", nil)
        }
        if lower.contains("amazon") {
            return ("Amazon Logistics", nil)
        }
        return (nil, nil)
    }

    public func detectOrderNumber(in text: String) -> String? {
        // Amazon format: 408-1928374-1234567
        if let amz = firstMatch(in: text, pattern: #"\b([0-9]{3}-[0-9]{7}-[0-9]{7})\b"#) {
            return amz
        }
        // Generic Order #12345 or Order ID: KT-4821 — must contain at least one digit so words like "confirmation" never match
        return firstMatch(in: text, pattern: #"(?i)order\s*(?:id|no|number|#)?[:\s#]+((?=[A-Z0-9-]*\d)[A-Z0-9-]{3,20})\b"#)
    }

    public func detectTrackingURL(in text: String) -> String? {
        if let amz = firstMatch(in: text, pattern: #"(https://track\.amazon\.[a-z.]+/tracking/[^\s"'<>]+)"#) {
            return amz
        }
        return firstMatch(in: text, pattern: #"(https://[^\s"'<>]*(?:track|shipment|awb)[^\s"'<>]*)"#)
    }

    private func inferStatus(from text: String, hasTracking: Bool) -> OrderStatus {
        let lower = text.lowercased()
        if lower.contains("cancelled") || lower.contains("canceled") {
            return .cancelled
        }
        if lower.contains("has been delivered") || lower.contains("was delivered") || lower.contains("package delivered") {
            return .delivered
        }
        if lower.contains("out for delivery") || lower.contains("arriving today") {
            return .outForDelivery
        }
        if lower.contains("shipped") || lower.contains("dispatched") || lower.contains("in transit") || hasTracking {
            return .inTransit
        }
        return .ordered
    }

    private func inferETA(from text: String, status: OrderStatus?) -> String {
        if status == .outForDelivery { return "Today" }
        if status == .delivered { return "Delivered" }
        if status == .cancelled { return "Cancelled" }
        let lower = text.lowercased()
        if lower.contains("arriving today") || lower.contains("delivery today") || lower.contains("deliver today") {
            return "Today"
        }
        if lower.contains("arriving tomorrow") || lower.contains("delivery tomorrow") || lower.contains("deliver tomorrow") {
            return "Tomorrow"
        }
        let pattern = #"(?i)(?:arriving|estimated delivery(?:\s+date)?|expected delivery(?:\s+date)?|expected by|delivery by|arrives)(?:\s+is|\s+on|\s+by)?[:\s]+(\d{1,2}\s+[A-Za-z]{3,9}(?:\s+\d{4})?|[A-Za-z]{3,9}\s+\d{1,2}(?:,?\s*\d{4})?|\d{1,2}[/-]\d{1,2}(?:[/-]\d{2,4})?)"#
        if let match = firstMatch(in: text, pattern: pattern) {
            let raw = match.trimmingCharacters(in: .whitespacesAndNewlines)
            return normalizeETADate(raw)
        }
        return ""
    }

    private func normalizeETADate(_ raw: String) -> String {
        let formats = ["dd MMM yyyy", "d MMM yyyy", "dd MMMM yyyy", "d MMMM yyyy", "MMM d yyyy", "MMM dd yyyy", "MMM d, yyyy", "dd/MM/yyyy", "dd-MM-yyyy"]
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for fmt in formats {
            df.dateFormat = fmt
            if let date = df.date(from: raw) {
                if Calendar.current.isDateInToday(date) { return "Today" }
                if Calendar.current.isDateInTomorrow(date) { return "Tomorrow" }
                let out = DateFormatter()
                out.dateFormat = "MMM d"
                return out.string(from: date)
            }
        }
        return raw
    }

    // MARK: - Stage 3: Local Ollama Fallback

    private struct LLMResult: Decodable {
        let itemName: String?
        let merchant: String?
        let orderNumber: String?
        let carrier: String?
        let trackingNumber: String?
        let etaText: String?

        enum CodingKeys: String, CodingKey {
            case itemName = "item_name"
            case merchant
            case orderNumber = "order_number"
            case carrier
            case trackingNumber = "tracking_number"
            case etaText = "eta_text"
        }
    }

    private func extractWithOllama(subject: String, sender: String, text: String) async -> LLMResult? {
        guard let ollamaURL else { return nil }
        let snippet = String(text.prefix(2400))
        let prompt = """
        Extract e-commerce order details from this email and return ONLY valid JSON with keys:
        item_name, merchant, order_number, carrier, tracking_number, eta_text (use null if unknown).
        From: \(sender)
        Subject: \(subject)
        Body:
        \(snippet)
        """
        struct ReqBody: Encodable {
            let model: String
            let prompt: String
            let format: String
            let stream: Bool
        }
        var req = URLRequest(url: ollamaURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 4.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONEncoder().encode(ReqBody(model: ollamaModel, prompt: prompt, format: "json", stream: false))

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return nil
        }
        struct OllamaResp: Decodable { let response: String }
        guard let outer = try? JSONDecoder().decode(OllamaResp.self, from: data),
              let innerData = outer.response.data(using: .utf8) else {
            return nil
        }
        return try? JSONDecoder().decode(LLMResult.self, from: innerData)
    }

    // MARK: - Helpers

    private func isOrderRelated(subject: String, body: String) -> Bool {
        let subjLower = subject.lowercased()
        let spamTerms = [
            "otp", "verification code", "password reset", "newsletter", "unsubscribe",
            "bank statement", "credit card bill", "regarding your recent", "feedback",
            "rate your", "review your", "how was your", "mutual fund", "sip ",
            "last chance", "% off", "free 90 days", "refund on order"
        ]
        if spamTerms.contains(where: { subjLower.contains($0) }) {
            return false
        }
        let lower = (subject + " " + body.prefix(600)).lowercased()
        let keywords = ["order", "shipped", "shipping", "tracking", "delivery", "dispatched", "awb", "waybill", "out for delivery", "delivered", "cancelled", "canceled"]
        return keywords.contains { lower.contains($0) }
    }

    private func extractMerchantName(from sender: String) -> String {
        if let name = sender.split(separator: "<").first {
            let cleaned = name.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty && !cleaned.contains("@") {
                return cleaned
            }
        }
        if let domain = sender.split(separator: "@").last?.split(separator: ">").first {
            let root = domain.split(separator: ".").first.map(String.init) ?? String(domain)
            return root.capitalized
        }
        return "Online Store"
    }

    private func extractItemFromBody(_ text: String) -> String? {
        if let shopify = firstMatch(in: text, pattern: #"Items in this shipment\s+(.+?)\s*(?:×|\bx\s*\d+|If you have)"#) {
            let trimmed = shopify.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 3 && trimmed.count <= 90 {
                return trimmed
            }
        }
        return nil
    }

    private func cleanItemFromSubject(_ subject: String) -> String? {
        let cleaned = subject
            .replacingOccurrences(of: #"(?i)\b(your|order|confirmation|confirmed|shipped|delivered|cancelled|canceled|has been|is|was|for|thank you|thanks|update|dispatched)\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"#?[A-Z0-9-]{4,20}"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[^A-Za-z0-9\s&+]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.count >= 4 ? cleaned : nil
    }

    private func stripHTML(_ html: String) -> String {
        html
            .replacingOccurrences(of: #"<style[^>]*>[\s\S]*?</style>"#, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<script[^>]*>[\s\S]*?</script>"#, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let r = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r])
    }
}
