import AppKit
import Foundation
import Observation
import PocketDockCore
import UserNotifications
import WidgetKit

extension Notification.Name {
    public static let pocketDockNotificationsAuthorized = Notification.Name("pocketDockNotificationsAuthorized")
}

@MainActor
@Observable
public final class PockerViewModel {
    // Orders state
    public private(set) var orders: [OrderRecord] = []
    public private(set) var emailsByOrder: [String: [OrderEmailRecord]] = [:]
    public private(set) var connectedAccounts: [GmailAccount] = []
    public private(set) var isGmailConnected: Bool = false
    public var selectedOrderId: String?
    public var editingOrderId: String?
    public var showArchive: Bool = false
    public var searchQuery: String = ""
    public var isSigningIn: Bool = false
    public var isSyncing: Bool = false
    public var lastSyncText: String = "Ready"
    public var errorMessage: String?
    public var showSettings: Bool = false
    public var ship24ApiKey: String = ""

    // Modular Hub state
    public private(set) var hubState: PockerHubState
    public var selectedModule: PockerModule = .orders
    public private(set) var meetings: [MeetingEntry] = []
    public private(set) var appleReminders: [ReminderEntry] = []
    public private(set) var contactBirthdays: [BirthdayEntry] = []

    public private(set) var hasCalendarAccess: Bool = false
    public private(set) var hasRemindersAccess: Bool = false
    public private(set) var hasContactsAccess: Bool = false

    private let store: OrderStore
    private let auth: GmailAuthManager
    private let syncService: GmailSyncService
    private let tracker: CarrierTrackerService
    private let hubStore: PockerHubStore
    private let integrations: AppleIntegrationsService

    public init() {
        let dbURL = OrderStore.defaultDatabaseURL()
        self.store = try! OrderStore(databaseURL: dbURL)
        self.auth = GmailAuthManager()
        self.syncService = GmailSyncService(auth: auth, store: store)
        self.tracker = CarrierTrackerService()
        self.hubStore = PockerHubStore()
        self.integrations = AppleIntegrationsService()
        self.ship24ApiKey = tracker.ship24APIKey ?? ""
        self.connectedAccounts = auth.accounts
        self.isGmailConnected = auth.isSignedIn
        self.hubState = hubStore.load()

        if let first = hubState.modulePrefs.first(where: \.isEnabled)?.module {
            self.selectedModule = first
        }

        try? store.purgeLegacyDemoRows()
        if (try? store.getSyncValue(forKey: "extractor_version")) != "4" {
            try? store.clearAllData()
            auth.clearHistoryIds()
            try? store.setSyncValue("4", forKey: "extractor_version")
        }

        if isGmailConnected {
            reloadOrders()
            if orders.isEmpty {
                Task { await syncNow() }
            }
        }
        integrations.syncWellnessNotifications(for: hubState.wellness)
        integrations.syncCycleNotification(summary: cycleSummary, config: hubState.cycleConfig)
        integrations.syncReminderNotifications(reminders: allReminders)
        integrations.syncBirthdayNotifications(birthdays: upcomingBirthdays)
        NotificationCenter.default.addObserver(forName: .pocketDockNotificationsAuthorized, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.resyncAllNotifications()
            }
        }
        Task {
            await refreshNotificationStatus()
            await refreshAppleIntegrations()
        }
    }

    // MARK: - Module Preferences & Ordering

    public var enabledModules: [PockerModule] {
        hubState.modulePrefs.filter(\.isEnabled).map(\.module)
    }

    public func isModuleEnabled(_ module: PockerModule) -> Bool {
        hubState.modulePrefs.first(where: { $0.module == module })?.isEnabled ?? true
    }

    public func toggleModule(_ module: PockerModule, enabled: Bool) {
        hubState.modulePrefs = hubStore.setModuleEnabled(module, enabled: enabled)
        if !enabled && selectedModule == module {
            selectedModule = enabledModules.first ?? .orders
        } else if enabled && !enabledModules.contains(selectedModule) {
            selectedModule = module
        }
    }

    public func moveModule(at index: Int, direction: Int) {
        hubState.modulePrefs = hubStore.moveModule(at: index, direction: direction)
    }

    public var menuBarIconName: String {
        if isModuleEnabled(.meetings), let next = meetings.first, next.startDate.timeIntervalSinceNow < 1800 {
            return "video.fill"
        }
        return "tray.full.fill"
    }

    public var menuBarBadgeCount: Int {
        var total = 0
        if isModuleEnabled(.orders) { total += activeMenuBarOrderCount }
        if isModuleEnabled(.reminders) { total += allReminders.count }
        if isModuleEnabled(.meetings) { total += meetings.filter { $0.startDate.timeIntervalSinceNow < 3600 }.count }
        return total
    }

    // MARK: - Orders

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
        orders.filter { $0.status.isArchived }.sorted { $0.updatedAt > $1.updatedAt }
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

    public var activeMenuBarOrderCount: Int {
        arrivingTodayCount + inTransitCount + reviewCount
    }

    public func reloadOrders() {
        do {
            orders = try store.listOrders()
            var map: [String: [OrderEmailRecord]] = [:]
            for order in orders {
                map[order.id] = try store.emails(forOrderId: order.id)
            }
            emailsByOrder = map
            if selectedOrderId == nil { selectedOrderId = orders.first?.id }
            OrderStore.saveOrdersSnapshot(orders)
            WidgetCenter.shared.reloadAllTimelines()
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

            for order in orders where order.status != .delivered && !order.trackingNumber.isEmpty {
                if let patch = try await tracker.fetchLiveStatus(for: order) {
                    try store.upsertOrder(patch: patch, source: .auto)
                }
            }

            reloadOrders()
            for order in orders where order.status == .outForDelivery && !previouslyOut.contains(order.id) {
                integrations.scheduleNotification(
                    id: "order-\(order.id)",
                    title: "Out for Delivery Today",
                    body: "\(order.itemName) via \(order.carrier.isEmpty ? "Courier" : order.carrier)"
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        await refreshAppleIntegrations()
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
            let existing = orders.first(where: { $0.id == orderId })
            try store.upsertOrder(
                patch: OrderPatch(
                    id: orderId,
                    itemName: existing?.itemName == itemName ? nil : itemName,
                    merchant: existing?.merchant == merchant ? nil : merchant,
                    orderNumber: existing?.orderNumber == orderNumber ? nil : orderNumber,
                    status: existing?.status == status ? nil : status,
                    carrier: existing?.carrier == carrier ? nil : carrier,
                    trackingNumber: existing?.trackingNumber == trackingNumber ? nil : trackingNumber,
                    etaText: existing?.etaText == etaText ? nil : etaText
                ),
                source: .manual
            )
            editingOrderId = nil
            reloadOrders()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func addManualOrder() {
        do {
            let created = try store.upsertOrder(
                patch: OrderPatch(itemName: "New Order", merchant: "Custom Store", status: .ordered, etaText: "TBD"),
                source: .manual
            )
            selectedOrderId = created.id
            editingOrderId = created.id
            reloadOrders()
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
            reloadOrders()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteOrder(id: String) {
        try? store.deleteOrder(id: id)
        if selectedOrderId == id { selectedOrderId = nil }
        if editingOrderId == id { editingOrderId = nil }
        reloadOrders()
    }

    public func openTracking(for order: OrderRecord) {
        guard let url = tracker.trackingURL(for: order) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Apple Integrations (Meetings, Reminders, Contacts)

    public func refreshAppleIntegrations() async {
        hasCalendarAccess = integrations.hasCalendarAccess
        hasRemindersAccess = integrations.hasRemindersAccess
        hasContactsAccess = integrations.hasContactsAccess

        if hasCalendarAccess && isModuleEnabled(.meetings) {
            meetings = integrations.fetchUpcomingMeetings(hoursAhead: 24)
            for m in meetings.prefix(3) {
                let notifyAt = m.startDate.addingTimeInterval(-300)
                if notifyAt.timeIntervalSinceNow > 5 {
                    integrations.scheduleNotification(
                        id: "meeting-\(m.id)",
                        title: "Meeting in 5 minutes",
                        body: m.title,
                        at: notifyAt
                    )
                }
            }
        }
        if hasRemindersAccess && isModuleEnabled(.reminders) {
            appleReminders = await integrations.fetchAppleReminders()
        }
        if hasContactsAccess && isModuleEnabled(.birthdays) {
            contactBirthdays = integrations.fetchContactBirthdays()
        }
        PockerHubStore.saveExtrasSnapshot(
            WidgetExtrasSnapshot(
                contactBirthdays: contactBirthdays,
                appleReminders: appleReminders,
                upcomingMeetings: meetings
            )
        )
        integrations.syncReminderNotifications(reminders: allReminders)
        integrations.syncBirthdayNotifications(birthdays: upcomingBirthdays)
        WidgetCenter.shared.reloadAllTimelines()
    }

    public private(set) var notificationAuthorized: Bool = false

    public func refreshNotificationStatus() async {
        let status = await integrations.notificationAuthorizationStatus()
        notificationAuthorized = (status == .authorized || status == .provisional)
    }

    public func resyncAllNotifications() {
        integrations.syncWellnessNotifications(for: hubState.wellness)
        integrations.syncCycleNotification(summary: cycleSummary, config: hubState.cycleConfig)
        integrations.syncReminderNotifications(reminders: allReminders)
        integrations.syncBirthdayNotifications(birthdays: upcomingBirthdays)
        Task { await refreshNotificationStatus() }
    }

    public func sendTestNotification() {
        integrations.sendTestNotification()
        Task {
            try? await Task.sleep(for: .seconds(1))
            await refreshNotificationStatus()
        }
    }

    public func requestCalendarAccess() async {
        _ = await integrations.requestCalendarAccess()
        await refreshAppleIntegrations()
    }

    public func requestRemindersAccess() async {
        _ = await integrations.requestRemindersAccess()
        await refreshAppleIntegrations()
    }

    public func requestContactsAccess() async {
        _ = await integrations.requestContactsAccess()
        await refreshAppleIntegrations()
    }

    // MARK: - Notes

    public func addNote(title: String, body: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        hubState.notes.insert(QuickNote(title: t, body: body), at: 0)
        hubStore.save(hubState)
    }

    public func deleteNote(id: String) {
        hubState.notes.removeAll { $0.id == id }
        hubStore.save(hubState)
    }

    public func sendToAppleNotes(_ note: QuickNote) {
        integrations.exportToAppleNotes(title: note.title, body: note.body)
    }

    // MARK: - Reminders

    public var allReminders: [ReminderEntry] {
        (appleReminders + hubState.localReminders.filter { !$0.isCompleted })
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    public func addReminder(title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if hasRemindersAccess, integrations.createAppleReminder(title: t) {
            Task { await refreshAppleIntegrations() }
        } else {
            hubState.localReminders.insert(ReminderEntry(title: t), at: 0)
            hubStore.save(hubState)
        }
    }

    public func completeReminder(_ rem: ReminderEntry) {
        if rem.isFromAppleReminders {
            _ = integrations.completeAppleReminder(id: rem.id)
            appleReminders.removeAll { $0.id == rem.id }
        } else {
            hubState.localReminders.removeAll { $0.id == rem.id }
            hubStore.save(hubState)
        }
        integrations.syncReminderNotifications(reminders: allReminders)
    }

    // MARK: - Health (Water, Medicine & Stand Up)

    public func logWellness(id: String, amountML: Int? = nil) {
        guard let idx = hubState.wellness.firstIndex(where: { $0.id == id }) else { return }
        hubState.wellness[idx].completedToday += 1
        if hubState.wellness[idx].kind == .water {
            hubState.wellness[idx].completedML += (amountML ?? hubState.wellness[idx].servingML)
        }
        hubState.wellness[idx].lastCompletedAt = Date()
        hubState.wellness[idx].lastResetDay = WellnessItem.todayKey()
        hubStore.save(hubState)
        integrations.syncWellnessNotifications(for: hubState.wellness)
    }

    public func updateWellness(_ updated: WellnessItem) {
        guard let idx = hubState.wellness.firstIndex(where: { $0.id == updated.id }) else { return }
        hubState.wellness[idx] = updated
        hubStore.save(hubState)
        integrations.syncWellnessNotifications(for: hubState.wellness)
    }

    public func addWellness(
        kind: WellnessKind,
        title: String,
        intervalMinutes: Int = 60,
        dailyGoal: Int = 8,
        dailyGoalML: Int = 2500,
        servingML: Int = 250,
        scheduledTimes: [String] = [],
        activeStartHour: Int = 9,
        activeEndHour: Int = 21
    ) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let item = WellnessItem(
            kind: kind,
            title: t,
            intervalMinutes: intervalMinutes,
            dailyGoal: dailyGoal,
            servingML: servingML,
            dailyGoalML: dailyGoalML,
            scheduledTimes: scheduledTimes,
            activeStartHour: activeStartHour,
            activeEndHour: activeEndHour
        )
        hubState.wellness.append(item)
        hubStore.save(hubState)
        integrations.syncWellnessNotifications(for: hubState.wellness)
    }

    public func deleteWellness(id: String) {
        hubState.wellness.removeAll { $0.id == id }
        hubStore.save(hubState)
        integrations.syncWellnessNotifications(for: hubState.wellness)
    }

    // MARK: - Birthdays

    public var upcomingBirthdays: [BirthdayEntry] {
        (contactBirthdays + hubState.birthdays)
            .sorted { $0.daysUntilNext() < $1.daysUntilNext() }
    }

    public func addBirthday(name: String, date: Date) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        let comps = Calendar.current.dateComponents([.month, .day], from: date)
        guard let m = comps.month, let d = comps.day else { return }
        hubState.birthdays.append(BirthdayEntry(name: n, month: m, day: d))
        hubStore.save(hubState)
        integrations.syncBirthdayNotifications(birthdays: upcomingBirthdays)
    }

    public func deleteBirthday(id: String) {
        hubState.birthdays.removeAll { $0.id == id }
        hubStore.save(hubState)
        integrations.syncBirthdayNotifications(birthdays: upcomingBirthdays)
    }

    // MARK: - Cycle / Period Tracking

    public var cycleSummary: CycleSummary? {
        CycleAnalyzer.analyze(logs: hubState.cycleLogs, config: hubState.cycleConfig)
    }

    public func logPeriod(startDate: Date, periodLengthDays: Int, flow: FlowIntensity, symptoms: [String]) {
        let entry = CycleLog(
            startDate: CycleAnalyzer.dateString(from: startDate),
            periodLengthDays: periodLengthDays,
            flow: flow,
            symptoms: symptoms
        )
        hubState.cycleLogs.removeAll { $0.startDate == entry.startDate }
        hubState.cycleLogs.append(entry)
        hubState.cycleLogs.sort { $0.startDate > $1.startDate }
        hubStore.save(hubState)
        integrations.syncCycleNotification(summary: cycleSummary, config: hubState.cycleConfig)
    }

    public func deleteCycleLog(id: String) {
        hubState.cycleLogs.removeAll { $0.id == id }
        hubStore.save(hubState)
        integrations.syncCycleNotification(summary: cycleSummary, config: hubState.cycleConfig)
    }

    public func updateCycleConfig(_ config: CycleConfig) {
        hubState.cycleConfig = config
        hubStore.save(hubState)
        integrations.syncCycleNotification(summary: cycleSummary, config: hubState.cycleConfig)
    }
}
