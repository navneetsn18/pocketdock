import Foundation
import SQLite3

public enum OrderStoreError: Error, LocalizedError {
    case openDatabaseFailed(String)
    case prepareFailed(String)
    case stepFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openDatabaseFailed(let msg): return "SQLite open failed: \(msg)"
        case .prepareFailed(let msg): return "SQLite prepare failed: \(msg)"
        case .stepFailed(let msg): return "SQLite step failed: \(msg)"
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Thread-safe SQLite store supporting field-level manual locks and email thread grouping.
public final class OrderStore: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSLock()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(databaseURL: URL) throws {
        let dir = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        if sqlite3_open(databaseURL.path, &handle) != SQLITE_OK {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown error"
            sqlite3_close(handle)
            throw OrderStoreError.openDatabaseFailed(msg)
        }
        self.db = handle
        try migrate()
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    public static let appGroupIdentifier = "S3L379K8VZ.com.pocketdock.app"

    public static func defaultDatabaseURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let localPocketDockDir = appSupport.appendingPathComponent("PocketDock", isDirectory: true)
        let localDB = localPocketDockDir.appendingPathComponent("pocketdock.sqlite")

        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            let groupDir = groupURL.appendingPathComponent("PocketDock", isDirectory: true)
            let groupDB = groupDir.appendingPathComponent("pocketdock.sqlite")
            if !FileManager.default.fileExists(atPath: groupDB.path) && FileManager.default.fileExists(atPath: localDB.path) {
                try? FileManager.default.createDirectory(at: groupDir, withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: localDB, to: groupDB)
                for suffix in ["-wal", "-shm"] {
                    let src = URL(fileURLWithPath: localDB.path + suffix)
                    let dst = URL(fileURLWithPath: groupDB.path + suffix)
                    if FileManager.default.fileExists(atPath: src.path) {
                        try? FileManager.default.copyItem(at: src, to: dst)
                    }
                }
            }
            return groupDB
        }

        if !FileManager.default.fileExists(atPath: localDB.path) {
            for (dir, file) in [("Pocker", "pocker.sqlite"), ("Parcel", "parcel.sqlite")] {
                let legacyDB = appSupport.appendingPathComponent(dir, isDirectory: true).appendingPathComponent(file)
                if FileManager.default.fileExists(atPath: legacyDB.path) {
                    try? FileManager.default.createDirectory(at: localPocketDockDir, withIntermediateDirectories: true)
                    try? FileManager.default.copyItem(at: legacyDB, to: localDB)
                    break
                }
            }
        }
        return localDB
    }

    public static func defaultOrdersSnapshotURL() -> URL {
        defaultDatabaseURL().deletingLastPathComponent().appendingPathComponent("orders_snapshot.json")
    }

    public static func saveOrdersSnapshot(_ orders: [OrderRecord], to url: URL = defaultOrdersSnapshotURL()) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(orders) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public static func loadOrdersSnapshot(from url: URL = defaultOrdersSnapshotURL()) -> [OrderRecord]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode([OrderRecord].self, from: data)
    }

    private func migrate() throws {
        let sql = """
        PRAGMA journal_mode = WAL;
        CREATE TABLE IF NOT EXISTS orders (
            id TEXT PRIMARY KEY,
            item_name TEXT NOT NULL,
            merchant TEXT NOT NULL,
            order_number TEXT NOT NULL DEFAULT '',
            status TEXT NOT NULL,
            carrier TEXT NOT NULL DEFAULT '',
            tracking_number TEXT NOT NULL DEFAULT '',
            tracking_url TEXT NOT NULL DEFAULT '',
            eta_text TEXT NOT NULL DEFAULT '',
            locked_fields TEXT NOT NULL DEFAULT '[]',
            confidence REAL NOT NULL DEFAULT 1.0,
            updated_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS order_emails (
            gmail_message_id TEXT PRIMARY KEY,
            gmail_thread_id TEXT NOT NULL,
            order_id TEXT NOT NULL,
            subject TEXT NOT NULL,
            sender TEXT NOT NULL,
            received_at REAL NOT NULL,
            extracted_stage TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_order_emails_order_id ON order_emails(order_id);
        CREATE INDEX IF NOT EXISTS idx_order_emails_thread_id ON order_emails(gmail_thread_id);
        CREATE TABLE IF NOT EXISTS sync_state (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );
        """
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "Migration error"
            sqlite3_free(errMsg)
            throw OrderStoreError.stepFailed(msg)
        }
    }

    public func listOrders() throws -> [OrderRecord] {
        lock.lock()
        defer { lock.unlock() }

        let sql = """
        SELECT id, item_name, merchant, order_number, status, carrier, tracking_number, tracking_url, eta_text, locked_fields, confidence, updated_at
        FROM orders
        ORDER BY updated_at DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw OrderStoreError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }

        var results: [OrderRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(readOrderRow(stmt))
        }
        return results
    }

    public func emails(forOrderId orderId: String) throws -> [OrderEmailRecord] {
        lock.lock()
        defer { lock.unlock() }

        let sql = """
        SELECT gmail_message_id, gmail_thread_id, order_id, subject, sender, received_at, extracted_stage
        FROM order_emails
        WHERE order_id = ?
        ORDER BY received_at DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw OrderStoreError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, orderId, -1, SQLITE_TRANSIENT)

        var results: [OrderEmailRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            results.append(OrderEmailRecord(
                gmailMessageId: columnText(stmt, 0),
                gmailThreadId: columnText(stmt, 1),
                orderId: columnText(stmt, 2),
                subject: columnText(stmt, 3),
                sender: columnText(stmt, 4),
                receivedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5)),
                extractedStage: columnText(stmt, 6)
            ))
        }
        return results
    }

    @discardableResult
    public func upsertOrder(patch: OrderPatch, source: UpdateSource) throws -> OrderRecord {
        lock.lock()
        defer { lock.unlock() }

        let existing = try findMatchingOrderUnlocked(patch: patch)
        let now = Date()

        if var order = existing {
            apply(patch: patch, to: &order, source: source)
            order.updatedAt = now
            try saveOrderUnlocked(order)
            if var email = patch.email {
                email.orderId = order.id
                try saveEmailUnlocked(email)
            }
            return order
        } else {
            var order = OrderRecord(
                id: patch.id ?? UUID().uuidString,
                itemName: patch.itemName?.nonEmpty ?? "Unknown Item",
                merchant: patch.merchant?.nonEmpty ?? "Online Store",
                orderNumber: patch.orderNumber ?? "",
                status: patch.status ?? .ordered,
                carrier: patch.carrier ?? "",
                trackingNumber: patch.trackingNumber ?? "",
                trackingURL: patch.trackingURL ?? "",
                etaText: patch.etaText ?? "",
                lockedFields: [],
                confidence: patch.confidence ?? (source == .manual ? 1.0 : 0.8),
                updatedAt: now
            )
            if source == .manual {
                markEditedFields(patch: patch, on: &order)
            }
            try saveOrderUnlocked(order)
            if var email = patch.email {
                email.orderId = order.id
                try saveEmailUnlocked(email)
            }
            return order
        }
    }

    public func deleteOrder(id: String) throws {
        lock.lock()
        defer { lock.unlock() }

        for sql in ["DELETE FROM order_emails WHERE order_id = ?;", "DELETE FROM orders WHERE id = ?;"] {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw OrderStoreError.prepareFailed(lastError())
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
            if sqlite3_step(stmt) != SQLITE_DONE {
                throw OrderStoreError.stepFailed(lastError())
            }
        }
    }

    /// Removes all orders, emails, and sync history so Gmail can perform a clean re-sync.
    public func clearAllData() throws {
        lock.lock()
        defer { lock.unlock() }
        let sql = "DELETE FROM order_emails; DELETE FROM orders; DELETE FROM sync_state;"
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "Clear failed"
            sqlite3_free(errMsg)
            throw OrderStoreError.stepFailed(msg)
        }
    }

    /// Cleans up any leftover demo rows from earlier builds that lack linked Gmail messages.
    public func purgeLegacyDemoRows() throws {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
        DELETE FROM orders
        WHERE id NOT IN (SELECT DISTINCT order_id FROM order_emails)
          AND order_number IN ('KT-4821', 'AL-9920', '408-1928374-1234567', 'AK-7712');
        """
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "Purge failed"
            sqlite3_free(errMsg)
            throw OrderStoreError.stepFailed(msg)
        }
    }

    public func unlockField(_ field: OrderField, forOrderId id: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard var order = try fetchByIdUnlocked(id) else { return }
        order.lockedFields.remove(field)
        try saveOrderUnlocked(order)
    }

    public func getSyncValue(forKey key: String) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT value FROM sync_state WHERE key = ?;", -1, &stmt, nil) == SQLITE_OK else {
            throw OrderStoreError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return columnText(stmt, 0)
        }
        return nil
    }

    public func setSyncValue(_ value: String, forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?);", -1, &stmt, nil) == SQLITE_OK else {
            throw OrderStoreError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, value, -1, SQLITE_TRANSIENT)
        if sqlite3_step(stmt) != SQLITE_DONE {
            throw OrderStoreError.stepFailed(lastError())
        }
    }

    // MARK: - Private Helpers

    private func apply(patch: OrderPatch, to order: inout OrderRecord, source: UpdateSource) {
        func canUpdate(_ field: OrderField) -> Bool {
            source == .manual || !order.lockedFields.contains(field)
        }

        if let v = patch.itemName?.nonEmpty, canUpdate(.itemName) { order.itemName = v }
        if let v = patch.merchant?.nonEmpty, canUpdate(.merchant) { order.merchant = v }
        if let v = patch.orderNumber?.nonEmpty, canUpdate(.orderNumber) { order.orderNumber = v }
        if let v = patch.carrier?.nonEmpty, canUpdate(.carrier) { order.carrier = v }
        if let v = patch.trackingNumber?.nonEmpty, canUpdate(.trackingNumber) { order.trackingNumber = v }
        if let v = patch.trackingURL?.nonEmpty, canUpdate(.trackingURL) { order.trackingURL = v }
        if let v = patch.etaText?.nonEmpty, canUpdate(.etaText) { order.etaText = v }

        if let nextStatus = patch.status {
            let allowTerminalDelivery = (source == .auto && nextStatus == .delivered && order.status != .cancelled)
            if canUpdate(.status) || allowTerminalDelivery {
                if source == .manual || nextStatus.progressRank >= order.status.progressRank {
                    order.status = nextStatus
                }
            }
        }

        if let conf = patch.confidence, source == .auto {
            order.confidence = max(order.confidence, conf)
        }

        if source == .manual {
            markEditedFields(patch: patch, on: &order)
        }
    }

    private func markEditedFields(patch: OrderPatch, on order: inout OrderRecord) {
        if patch.itemName != nil { order.lockedFields.insert(.itemName) }
        if patch.merchant != nil { order.lockedFields.insert(.merchant) }
        if patch.orderNumber != nil { order.lockedFields.insert(.orderNumber) }
        if patch.status != nil { order.lockedFields.insert(.status) }
        if patch.carrier != nil { order.lockedFields.insert(.carrier) }
        if patch.trackingNumber != nil { order.lockedFields.insert(.trackingNumber) }
        if patch.trackingURL != nil { order.lockedFields.insert(.trackingURL) }
        if patch.etaText != nil { order.lockedFields.insert(.etaText) }
    }

    private func findMatchingOrderUnlocked(patch: OrderPatch) throws -> OrderRecord? {
        if let id = patch.id, let found = try fetchByIdUnlocked(id) {
            return found
        }
        if let tracking = patch.trackingNumber?.nonEmpty {
            let sql = "SELECT id, item_name, merchant, order_number, status, carrier, tracking_number, tracking_url, eta_text, locked_fields, confidence, updated_at FROM orders WHERE tracking_number = ? LIMIT 1;"
            if let found = try fetchSingleUnlocked(sql: sql, bindings: [tracking]) { return found }
        }
        if let orderNum = patch.orderNumber?.nonEmpty {
            let sql = "SELECT id, item_name, merchant, order_number, status, carrier, tracking_number, tracking_url, eta_text, locked_fields, confidence, updated_at FROM orders WHERE order_number = ? LIMIT 1;"
            if let found = try fetchSingleUnlocked(sql: sql, bindings: [orderNum]) {
                return found
            }
        }
        if let threadId = patch.email?.gmailThreadId.nonEmpty {
            let sql = """
            SELECT o.id, o.item_name, o.merchant, o.order_number, o.status, o.carrier, o.tracking_number, o.tracking_url, o.eta_text, o.locked_fields, o.confidence, o.updated_at
            FROM orders o
            INNER JOIN order_emails e ON e.order_id = o.id
            WHERE e.gmail_thread_id = ?
            LIMIT 1;
            """
            if let found = try fetchSingleUnlocked(sql: sql, bindings: [threadId]),
               !conflicts(existing: found, patch: patch) {
                return found
            }
        }
        return nil
    }

    private func conflicts(existing: OrderRecord, patch: OrderPatch) -> Bool {
        if let newTrack = patch.trackingNumber?.nonEmpty,
           let oldTrack = existing.trackingNumber.nonEmpty,
           newTrack != oldTrack {
            return true
        }
        if let newOrder = patch.orderNumber?.nonEmpty,
           let oldOrder = existing.orderNumber.nonEmpty,
           newOrder != oldOrder {
            return true
        }
        return false
    }

    private func fetchByIdUnlocked(_ id: String) throws -> OrderRecord? {
        let sql = "SELECT id, item_name, merchant, order_number, status, carrier, tracking_number, tracking_url, eta_text, locked_fields, confidence, updated_at FROM orders WHERE id = ? LIMIT 1;"
        return try fetchSingleUnlocked(sql: sql, bindings: [id])
    }

    private func fetchSingleUnlocked(sql: String, bindings: [String]) throws -> OrderRecord? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw OrderStoreError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        for (idx, val) in bindings.enumerated() {
            sqlite3_bind_text(stmt, Int32(idx + 1), val, -1, SQLITE_TRANSIENT)
        }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return readOrderRow(stmt)
        }
        return nil
    }

    private func saveOrderUnlocked(_ order: OrderRecord) throws {
        let sql = """
        INSERT OR REPLACE INTO orders
        (id, item_name, merchant, order_number, status, carrier, tracking_number, tracking_url, eta_text, locked_fields, confidence, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw OrderStoreError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }

        let lockedJSON = (try? String(data: encoder.encode(Array(order.lockedFields)), encoding: .utf8)) ?? "[]"
        sqlite3_bind_text(stmt, 1, order.id, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, order.itemName, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 3, order.merchant, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 4, order.orderNumber, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 5, order.status.rawValue, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 6, order.carrier, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 7, order.trackingNumber, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 8, order.trackingURL, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 9, order.etaText, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 10, lockedJSON, -1, SQLITE_TRANSIENT)
        sqlite3_bind_double(stmt, 11, order.confidence)
        sqlite3_bind_double(stmt, 12, order.updatedAt.timeIntervalSince1970)

        if sqlite3_step(stmt) != SQLITE_DONE {
            throw OrderStoreError.stepFailed(lastError())
        }
    }

    private func saveEmailUnlocked(_ email: OrderEmailRecord) throws {
        let sql = """
        INSERT OR REPLACE INTO order_emails
        (gmail_message_id, gmail_thread_id, order_id, subject, sender, received_at, extracted_stage)
        VALUES (?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw OrderStoreError.prepareFailed(lastError())
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, email.gmailMessageId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, email.gmailThreadId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 3, email.orderId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 4, email.subject, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 5, email.sender, -1, SQLITE_TRANSIENT)
        sqlite3_bind_double(stmt, 6, email.receivedAt.timeIntervalSince1970)
        sqlite3_bind_text(stmt, 7, email.extractedStage, -1, SQLITE_TRANSIENT)
        if sqlite3_step(stmt) != SQLITE_DONE {
            throw OrderStoreError.stepFailed(lastError())
        }
    }

    private func readOrderRow(_ stmt: OpaquePointer?) -> OrderRecord {
        let lockedStr = columnText(stmt, 9)
        let lockedArray = (try? decoder.decode([OrderField].self, from: Data(lockedStr.utf8))) ?? []
        return OrderRecord(
            id: columnText(stmt, 0),
            itemName: columnText(stmt, 1),
            merchant: columnText(stmt, 2),
            orderNumber: columnText(stmt, 3),
            status: OrderStatus(rawValue: columnText(stmt, 4)) ?? .ordered,
            carrier: columnText(stmt, 5),
            trackingNumber: columnText(stmt, 6),
            trackingURL: columnText(stmt, 7),
            etaText: columnText(stmt, 8),
            lockedFields: Set(lockedArray),
            confidence: sqlite3_column_double(stmt, 10),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 11))
        )
    }

    private func columnText(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cStr)
    }

    private func lastError() -> String {
        db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite error"
    }
}

private extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
