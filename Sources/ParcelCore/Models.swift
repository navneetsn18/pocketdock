import Foundation

public enum OrderStatus: String, Codable, CaseIterable, Sendable {
    case ordered = "ordered"
    case inTransit = "in_transit"
    case outForDelivery = "out_for_delivery"
    case delivered = "delivered"
    case cancelled = "cancelled"
    case needsReview = "needs_review"

    public var displayTitle: String {
        switch self {
        case .ordered: return "Ordered"
        case .inTransit: return "In Transit"
        case .outForDelivery: return "Out for Delivery"
        case .delivered: return "Delivered"
        case .cancelled: return "Cancelled"
        case .needsReview: return "Needs Review"
        }
    }

    public var shortTitle: String {
        switch self {
        case .ordered: return "Ordered"
        case .inTransit: return "In Transit"
        case .outForDelivery: return "Out Today"
        case .delivered: return "Delivered"
        case .cancelled: return "Cancelled"
        case .needsReview: return "Review"
        }
    }

    /// Progression rank used to prevent auto-sync from regressing an active delivery.
    public var progressRank: Int {
        switch self {
        case .needsReview: return 0
        case .ordered: return 1
        case .inTransit: return 2
        case .outForDelivery: return 3
        case .delivered: return 4
        case .cancelled: return 5
        }
    }

    public var isArchived: Bool {
        self == .delivered || self == .cancelled
    }

    /// Sort priority for upcoming deliveries: closest arrival first.
    public var upcomingSortRank: Int {
        switch self {
        case .outForDelivery: return 0
        case .inTransit: return 1
        case .ordered: return 2
        case .needsReview: return 3
        case .delivered: return 4
        case .cancelled: return 5
        }
    }
}

public enum OrderField: String, Codable, CaseIterable, Sendable {
    case itemName
    case merchant
    case orderNumber
    case status
    case carrier
    case trackingNumber
    case trackingURL
    case etaText
}

public enum UpdateSource: String, Codable, Sendable {
    case auto
    case manual
}

public struct OrderRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var itemName: String
    public var merchant: String
    public var orderNumber: String
    public var status: OrderStatus
    public var carrier: String
    public var trackingNumber: String
    public var trackingURL: String
    public var etaText: String
    public var lockedFields: Set<OrderField>
    public var confidence: Double
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        itemName: String,
        merchant: String,
        orderNumber: String = "",
        status: OrderStatus = .ordered,
        carrier: String = "",
        trackingNumber: String = "",
        trackingURL: String = "",
        etaText: String = "",
        lockedFields: Set<OrderField> = [],
        confidence: Double = 1.0,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.itemName = itemName
        self.merchant = merchant
        self.orderNumber = orderNumber
        self.status = status
        self.carrier = carrier
        self.trackingNumber = trackingNumber
        self.trackingURL = trackingURL
        self.etaText = etaText
        self.lockedFields = lockedFields
        self.confidence = confidence
        self.updatedAt = updatedAt
    }

    public var carrierCode: String {
        let lower = carrier.lowercased()
        if lower.contains("bluedart") || lower.contains("blue dart") { return "BD" }
        if lower.contains("shadowfax") { return "SF" }
        if lower.contains("amazon") { return "AZ" }
        if lower.contains("delhivery") { return "DL" }
        if lower.contains("dtdc") { return "DT" }
        if lower.contains("xpressbees") { return "XB" }
        if lower.contains("ups") { return "UPS" }
        if lower.contains("fedex") { return "FX" }
        if lower.contains("dhl") { return "DHL" }
        if lower.contains("usps") { return "USPS" }
        let prefix = carrier.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2).uppercased()
        return prefix.isEmpty ? "PK" : String(prefix)
    }

    /// Dynamically resolves relative ETA ("Today", "Tomorrow", "Dec 7") against the current calendar day.
    public func displayETA(relativeTo now: Date = Date(), calendar: Calendar = .current) -> String {
        if let date = parsedETADate(relativeTo: now, calendar: calendar) {
            if calendar.isDate(date, inSameDayAs: now) { return "Today" }
            if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
               calendar.isDate(date, inSameDayAs: tomorrow) {
                return "Tomorrow"
            }
            let df = DateFormatter()
            df.dateFormat = "MMM d"
            return df.string(from: date)
        }
        return etaText.isEmpty ? status.shortTitle : etaText
    }

    /// Parses canonical `yyyy-MM-dd` or legacy `"Today"`/`"Tomorrow"`/`"MMM d"` relative to `updatedAt`.
    public func parsedETADate(relativeTo now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let trimmed = etaText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        if lower == "today" {
            return calendar.startOfDay(for: updatedAt)
        }
        if lower == "tomorrow" {
            let base = calendar.startOfDay(for: updatedAt)
            return calendar.date(byAdding: .day, value: 1, to: base)
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["yyyy-MM-dd", "MMM d, yyyy", "dd MMM yyyy", "d MMM yyyy"] {
            df.dateFormat = fmt
            if let d = df.date(from: trimmed) { return d }
        }
        df.dateFormat = "MMM d"
        if let d = df.date(from: trimmed) {
            let comps = calendar.dateComponents([.month, .day], from: d)
            let year = calendar.component(.year, from: now)
            return calendar.date(from: DateComponents(year: year, month: comps.month, day: comps.day))
        }
        return nil
    }
}

public struct OrderEmailRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: String { gmailMessageId }
    public var gmailMessageId: String
    public var gmailThreadId: String
    public var orderId: String
    public var subject: String
    public var sender: String
    public var receivedAt: Date
    public var extractedStage: String

    public init(
        gmailMessageId: String,
        gmailThreadId: String,
        orderId: String,
        subject: String,
        sender: String,
        receivedAt: Date = Date(),
        extractedStage: String
    ) {
        self.gmailMessageId = gmailMessageId
        self.gmailThreadId = gmailThreadId
        self.orderId = orderId
        self.subject = subject
        self.sender = sender
        self.receivedAt = receivedAt
        self.extractedStage = extractedStage
    }
}

public struct OrderPatch: Sendable {
    public var id: String?
    public var itemName: String?
    public var merchant: String?
    public var orderNumber: String?
    public var status: OrderStatus?
    public var carrier: String?
    public var trackingNumber: String?
    public var trackingURL: String?
    public var etaText: String?
    public var confidence: Double?
    public var email: OrderEmailRecord?

    public init(
        id: String? = nil,
        itemName: String? = nil,
        merchant: String? = nil,
        orderNumber: String? = nil,
        status: OrderStatus? = nil,
        carrier: String? = nil,
        trackingNumber: String? = nil,
        trackingURL: String? = nil,
        etaText: String? = nil,
        confidence: Double? = nil,
        email: OrderEmailRecord? = nil
    ) {
        self.id = id
        self.itemName = itemName
        self.merchant = merchant
        self.orderNumber = orderNumber
        self.status = status
        self.carrier = carrier
        self.trackingNumber = trackingNumber
        self.trackingURL = trackingURL
        self.etaText = etaText
        self.confidence = confidence
        self.email = email
    }
}
