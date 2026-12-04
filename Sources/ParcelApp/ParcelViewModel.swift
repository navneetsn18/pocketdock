import AppKit
import Foundation
import Observation
import ParcelCore
import UserNotifications

@MainActor
@Observable
public final class ParcelViewModel {
    public private(set) var orders: [OrderRecord] = []
    public private(set) var emailsByOrder: [String: [OrderEmailRecord]] = [:]
    public var selectedOrderId: String?
    public var editingOrderId: String?
    public var searchQuery: String = ""
    public var isSyncing: Bool = false
    public var lastSyncText: String = "Ready"
    public var errorMessage: String?
    public var showSettings: Bool = false

    public var googleClientId: String = ""
    public var ship24ApiKey: String = ""

    private let store: OrderStore
    private let auth: GmailAuthManager
    private let syncService: GmailSyncService
    private let tracker: CarrierTrackerService

    public init() {
        let dbURL = OrderStore.defaultDatabaseURL()
        self.store = try! OrderStore(databaseURL: dbURL)
        self.auth = GmailAuthManager()
        self.syncService = GmailSyncService(auth: auth, store: store)
        self.tracker = CarrierTrackerService()
        self.googleClientId = auth.clientId ?? ""
        self.ship24ApiKey = tracker.ship24APIKey ?? ""

        seedDemoIfEmpty()
        reload()
    }

    public var isGmailConnected: Bool { auth.isSignedIn }

    public var filteredOrders: [OrderRecord] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let active = orders.filter { $0.status != .delivered }
        guard !q.isEmpty else { return active }
        return orders.filter {
            $0.itemName.lowercased().contains(q)
                || $0.merchant.lowercased().contains(q)
                || $0.orderNumber.lowercased().contains(q)
                || $0.trackingNumber.lowercased().contains(q)
                || $0.carrier.lowercased().contains(q)
        }
    }

    public var arrivingTodayCount: Int {
        orders.filter { $0.status == .outForDelivery }.count
    }

    public var inTransitCount: Int {
        orders.filter { $0.status == .inTransit || $0.status == .ordered }.count
    }

    public var reviewCount: Int {
        orders.filter { $0.status == .needsReview }.count
    }

    public var activeMenuBarCount: Int {
        arrivingTodayCount + inTransitCount + reviewCount
    }

    public func reload() {
        do {
            orders = try store.listOrders()
            var map: [String: [OrderEmailRecord]] = [:]
            for order in orders {
                map[order.id] = try store.emails(forOrderId: order.id)
            }
            emailsByOrder = map
            if selectedOrderId == nil {
                selectedOrderId = orders.first?.id
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func saveSettings() {
        auth.clientId = googleClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        tracker.ship24APIKey = ship24ApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        showSettings = false
    }

    public func connectGmail() async {
        saveSettings()
        errorMessage = nil
        do {
            _ = try await auth.signIn()
            await syncNow()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func disconnectGmail() {
        auth.signOut()
        lastSyncText = "Disconnected"
    }

    public func syncNow() async {
        guard !isSyncing else { return }
        isSyncing = true
        errorMessage = nil
        defer { isSyncing = false }

        let previouslyOut = Set(orders.filter { $0.status == .outForDelivery }.map(\.id))

        do {
            if auth.isSignedIn {
                let count = try await syncService.syncNow()
                lastSyncText = count > 0 ? "Synced \(count) updates" : "Up to date"
            }

            // Poll live courier status for non-Amazon AWBs when Ship24 API key is configured
            for order in orders where order.status != .delivered && !order.trackingNumber.isEmpty {
                if let patch = try await tracker.fetchLiveStatus(for: order) {
                    try store.upsertOrder(patch: patch, source: .auto)
                }
            }

            reload()

            // Notify on newly out-for-delivery packages
            for order in orders where order.status == .outForDelivery && !previouslyOut.contains(order.id) {
                sendOutForDeliveryNotification(order: order)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func saveManualEdit(
        orderId: String,
        itemName: String,
        merchant: String,
        orderNumber: String,
        carrier: String,
        trackingNumber: String,
        status: OrderStatus,
        etaText: String
    ) {
        do {
            let patch = OrderPatch(
                id: orderId,
                itemName: itemName,
                merchant: merchant,
                orderNumber: orderNumber,
                status: status,
                carrier: carrier,
                trackingNumber: trackingNumber,
                etaText: etaText
            )
            try store.upsertOrder(patch: patch, source: .manual)
            editingOrderId = nil
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func addManualOrder() {
        do {
            let created = try store.upsertOrder(
                patch: OrderPatch(
                    itemName: "New Order",
                    merchant: "Custom Store",
                    status: .ordered,
                    etaText: "TBD"
                ),
                source: .manual
            )
            selectedOrderId = created.id
            editingOrderId = created.id
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteOrder(id: String) {
        try? store.deleteOrder(id: id)
        if selectedOrderId == id { selectedOrderId = nil }
        if editingOrderId == id { editingOrderId = nil }
        reload()
    }

    public func openTracking(for order: OrderRecord) {
        guard let url = tracker.trackingURL(for: order) else { return }
        NSWorkspace.shared.open(url)
    }

    private func sendOutForDeliveryNotification(order: OrderRecord) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let content = UNMutableNotificationContent()
        content.title = "Out for Delivery Today"
        content.body = "\(order.itemName) via \(order.carrier.isEmpty ? "Courier" : order.carrier)"
        content.sound = .default
        let req = UNNotificationRequest(identifier: "parcel-\(order.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    private func seedDemoIfEmpty() {
        guard (try? store.listOrders().isEmpty) == true else { return }
        let samples: [OrderPatch] = [
            OrderPatch(
                itemName: "Heavyweight Boxy Tee",
                merchant: "KuroThreads",
                orderNumber: "KT-4821",
                status: .outForDelivery,
                carrier: "BlueDart",
                trackingNumber: "78492018472",
                etaText: "Today 6 PM",
                confidence: 0.98
            ),
            OrderPatch(
                itemName: "Oversized Graphic Tee",
                merchant: "ArchiveLab",
                orderNumber: "AL-9920",
                status: .inTransit,
                carrier: "Shadowfax",
                trackingNumber: "SFX92837461",
                etaText: "Tomorrow",
                confidence: 0.94
            ),
            OrderPatch(
                itemName: "Keychron Q1 Pro Keycaps",
                merchant: "Amazon.in",
                orderNumber: "408-1928374-1234567",
                status: .inTransit,
                carrier: "Amazon Logistics",
                trackingNumber: "TBA309182736451",
                trackingURL: "https://track.amazon.in/tracking/TBA309182736451",
                etaText: "Dec 7",
                confidence: 0.96
            ),
            OrderPatch(
                itemName: "USB-C Braided Cable",
                merchant: "Anker Direct",
                orderNumber: "AK-7712",
                status: .needsReview,
                carrier: "Delhivery",
                trackingNumber: "",
                etaText: "Review",
                confidence: 0.60
            )
        ]
        for s in samples {
            _ = try? store.upsertOrder(patch: s, source: .auto)
        }
    }
}
