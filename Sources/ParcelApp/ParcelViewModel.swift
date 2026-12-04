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
    public private(set) var connectedAccounts: [GmailAccount] = []
    public var selectedOrderId: String?
    public var editingOrderId: String?
    public var showArchive: Bool = false
    public var searchQuery: String = ""
    public private(set) var isGmailConnected: Bool = false
    public var isSigningIn: Bool = false
    public var isSyncing: Bool = false
    public var lastSyncText: String = "Ready"
    public var errorMessage: String?
    public var showSettings: Bool = false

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
        self.ship24ApiKey = tracker.ship24APIKey ?? ""
        self.connectedAccounts = auth.accounts
        self.isGmailConnected = auth.isSignedIn

        try? store.purgeLegacyDemoRows()
        if (try? store.getSyncValue(forKey: "extractor_version")) != "4" {
            try? store.clearAllData()
            auth.clearHistoryIds()
            try? store.setSyncValue("4", forKey: "extractor_version")
        }
        if isGmailConnected {
            reload()
            if orders.isEmpty {
                Task { await syncNow() }
            }
        }
    }

    public var activeOrders: [OrderRecord] {
        orders
            .filter { !$0.status.isArchived }
            .sorted { a, b in
                if a.status.upcomingSortRank != b.status.upcomingSortRank {
                    return a.status.upcomingSortRank < b.status.upcomingSortRank
                }
                let aDays = etaDaysHint(a)
                let bDays = etaDaysHint(b)
                if aDays != bDays { return aDays < bDays }
                return a.updatedAt > b.updatedAt
            }
    }

    public var archivedOrders: [OrderRecord] {
        orders
            .filter { $0.status.isArchived }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    public var filteredOrders: [OrderRecord] {
        let base = showArchive ? archivedOrders : activeOrders
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return orders.filter {
            $0.itemName.lowercased().contains(q)
                || $0.merchant.lowercased().contains(q)
                || $0.orderNumber.lowercased().contains(q)
                || $0.trackingNumber.lowercased().contains(q)
                || $0.carrier.lowercased().contains(q)
        }
    }

    private func etaDaysHint(_ order: OrderRecord) -> Int {
        if let date = order.parsedETADate() {
            let today = Calendar.current.startOfDay(for: Date())
            let target = Calendar.current.startOfDay(for: date)
            return Calendar.current.dateComponents([.day], from: today, to: target).day ?? 999
        }
        return 999
    }

    public var arrivingTodayCount: Int {
        orders.filter { !$0.status.isArchived && ($0.status == .outForDelivery || $0.displayETA() == "Today") }.count
    }

    public var inTransitCount: Int {
        orders.filter { ($0.status == .inTransit || $0.status == .ordered) && $0.displayETA() != "Today" }.count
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
        tracker.ship24APIKey = ship24ApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        showSettings = false
    }

    public func connectGmail() async {
        saveSettings()
        errorMessage = nil
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            _ = try await auth.signIn()
            connectedAccounts = auth.accounts
            isGmailConnected = auth.isSignedIn
            await syncNow()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func removeAccount(email: String) {
        auth.removeAccount(email: email)
        connectedAccounts = auth.accounts
        isGmailConnected = auth.isSignedIn
        if !isGmailConnected {
            orders = []
            emailsByOrder = [:]
        }
    }

    public func disconnectGmail() {
        auth.signOutAll()
        connectedAccounts = []
        isGmailConnected = false
        orders = []
        emailsByOrder = [:]
        selectedOrderId = nil
        editingOrderId = nil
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

    public func resetAndResync() async {
        try? store.clearAllData()
        auth.clearHistoryIds()
        orders = []
        emailsByOrder = [:]
        selectedOrderId = nil
        editingOrderId = nil
        showSettings = false
        await syncNow()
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

    public func markAsDelivered(id: String) {
        do {
            try store.upsertOrder(
                patch: OrderPatch(id: id, status: .delivered, etaText: "Delivered"),
                source: .manual
            )
            if selectedOrderId == id { selectedOrderId = nil }
            if editingOrderId == id { editingOrderId = nil }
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
}
