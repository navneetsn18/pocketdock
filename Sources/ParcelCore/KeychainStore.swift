import Foundation

/// Stores credentials in an owner-only (`0600`) JSON file inside Application Support
/// so unsigned SwiftPM rebuilds do not trigger repeated macOS Keychain ACL prompts.
public enum KeychainStore {
    private static let lock = NSLock()

    private static var storeURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Parcel", isDirectory: true).appendingPathComponent("credentials.json")
    }

    public static func save(_ value: String, account: String) throws {
        lock.lock()
        defer { lock.unlock() }
        var dict = loadAllUnlocked()
        dict[account] = value
        try saveAllUnlocked(dict)
    }

    public static func load(account: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return loadAllUnlocked()[account]
    }

    public static func delete(account: String) {
        lock.lock()
        defer { lock.unlock() }
        var dict = loadAllUnlocked()
        dict.removeValue(forKey: account)
        try? saveAllUnlocked(dict)
    }

    private static func loadAllUnlocked() -> [String: String] {
        guard let data = try? Data(contentsOf: storeURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    private static func saveAllUnlocked(_ dict: [String: String]) throws {
        let dir = storeURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(dict)
        try data.write(to: storeURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storeURL.path)
    }
}
