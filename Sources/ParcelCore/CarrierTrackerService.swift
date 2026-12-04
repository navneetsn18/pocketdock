import Foundation

/// Polls multi-carrier tracking status via Ship24 (supports BlueDart, Shadowfax, Delhivery, DTDC, UPS, FedEx, DHL)
/// and builds 1-click direct tracking URLs (including Amazon.in / Amazon.com).
public final class CarrierTrackerService: @unchecked Sendable {
    private let apiKeyAccount = "ship24_api_key"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public var ship24APIKey: String? {
        get { KeychainStore.load(account: apiKeyAccount) }
        set {
            if let newValue, !newValue.isEmpty {
                try? KeychainStore.save(newValue, account: apiKeyAccount)
            } else {
                KeychainStore.delete(account: apiKeyAccount)
            }
        }
    }

    /// Returns a direct carrier or Amazon tracking URL for 1-click browser launch.
    public func trackingURL(for order: OrderRecord) -> URL? {
        if !order.trackingURL.isEmpty, let explicit = URL(string: order.trackingURL) {
            return explicit
        }
        let awb = order.trackingNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !awb.isEmpty else { return nil }
        let carrier = order.carrier.lowercased()

        if carrier.contains("bluedart") || carrier.contains("blue dart") {
            return URL(string: "https://www.bluedart.com/tracking?trackFor=0&trackNo=\(awb)")
        }
        if carrier.contains("delhivery") {
            return URL(string: "https://www.delhivery.com/track-v2/package/\(awb)")
        }
        if carrier.contains("shadowfax") {
            return URL(string: "https://tracker.shadowfax.in/#/track/\(awb)")
        }
        if carrier.contains("ups") {
            return URL(string: "https://www.ups.com/track?tracknum=\(awb)")
        }
        if carrier.contains("fedex") {
            return URL(string: "https://www.fedex.com/fedextrack/?trknbr=\(awb)")
        }
        if carrier.contains("dhl") {
            return URL(string: "https://www.dhl.com/en/express/tracking.html?AWB=\(awb)")
        }
        if carrier.contains("amazon") || awb.hasPrefix("TBA") {
            return URL(string: "https://track.amazon.in/tracking/\(awb)")
        }
        return URL(string: "https://www.17track.net/en/track#nums=\(awb)")
    }

    /// Queries Ship24 for live courier status. Skips Amazon internal TBA numbers (closed ecosystem).
    public func fetchLiveStatus(for order: OrderRecord) async throws -> OrderPatch? {
        let awb = order.trackingNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !awb.isEmpty,
              !awb.hasPrefix("TBA"),
              !order.carrier.lowercased().contains("amazon"),
              let apiKey = ship24APIKey, !apiKey.isEmpty else {
            return nil
        }

        var req = URLRequest(url: URL(string: "https://api.ship24.com/public/v1/trackers/track")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["trackingNumber": awb])

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return nil
        }

        return parseShip24Response(data: data, orderId: order.id)
    }

    public func parseShip24Response(data: Data, orderId: String) -> OrderPatch? {
        struct Resp: Decodable {
            struct DataNode: Decodable {
                struct Tracking: Decodable {
                    struct Shipment: Decodable {
                        struct Delivery: Decodable {
                            let estimatedDeliveryDate: String?
                        }
                        let statusMilestone: String?
                        let delivery: Delivery?
                    }
                    struct Event: Decodable {
                        let courierCode: String?
                        let status: String?
                    }
                    let shipment: Shipment?
                    let events: [Event]?
                }
                let trackings: [Tracking]?
            }
            let data: DataNode?
        }

        guard let decoded = try? JSONDecoder().decode(Resp.self, from: data),
              let tracking = decoded.data?.trackings?.first else {
            return nil
        }

        let milestone = (tracking.shipment?.statusMilestone ?? "").lowercased()
        let status: OrderStatus
        switch milestone {
        case "delivered": status = .delivered
        case "out_for_delivery": status = .outForDelivery
        case "in_transit", "info_received", "available_for_pickup": status = .inTransit
        default: status = .inTransit
        }

        let etaText = formatEstimatedDate(tracking.shipment?.delivery?.estimatedDeliveryDate, status: status)

        return OrderPatch(
            id: orderId,
            status: status,
            carrier: tracking.events?.first?.courierCode?.capitalized,
            etaText: etaText,
            confidence: 0.99
        )
    }

    private func formatEstimatedDate(_ isoString: String?, status: OrderStatus) -> String? {
        if status == .delivered { return "Delivered" }
        if status == .outForDelivery { return "Today" }
        guard let isoString, !isoString.isEmpty else { return nil }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = iso.date(from: isoString) ?? ISO8601DateFormatter().date(from: isoString)
        guard let date else { return nil }

        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInTomorrow(date) { return "Tomorrow" }
        let df = DateFormatter()
        df.dateFormat = "MMM d"
        return df.string(from: date)
    }
}
