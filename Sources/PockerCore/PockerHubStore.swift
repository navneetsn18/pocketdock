import Foundation

public struct PockerHubState: Codable, Sendable {
    public var modulePrefs: [ModulePreference]
    public var notes: [QuickNote]
    public var wellness: [WellnessItem]
    public var birthdays: [BirthdayEntry]
    public var localReminders: [ReminderEntry]

    public init(
        modulePrefs: [ModulePreference] = ModulePreference.defaultList,
        notes: [QuickNote] = [],
        wellness: [WellnessItem] = PockerHubStore.defaultWellness(),
        birthdays: [BirthdayEntry] = [],
        localReminders: [ReminderEntry] = []
    ) {
        self.modulePrefs = modulePrefs
        self.notes = notes
        self.wellness = wellness
        self.birthdays = birthdays
        self.localReminders = localReminders
    }
}

/// Thread-safe persistence store for Pocker's modules, ordering preferences, notes, wellness, birthdays, and local reminders.
public final class PockerHubStore: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(fileURL: URL = PockerHubStore.defaultFileURL()) {
        self.fileURL = fileURL
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    }

    public static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let target = base.appendingPathComponent("PocketDock", isDirectory: true).appendingPathComponent("hub.json")
        if !FileManager.default.fileExists(atPath: target.path) {
            let legacy = base.appendingPathComponent("Pocker", isDirectory: true).appendingPathComponent("hub.json")
            if FileManager.default.fileExists(atPath: legacy.path) {
                try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: legacy, to: target)
            }
        }
        return target
    }

    public static func defaultWellness() -> [WellnessItem] {
        [
            WellnessItem(kind: .water, title: "Drink Water", intervalMinutes: 60, dailyGoal: 8),
            WellnessItem(kind: .medicine, title: "Daily Vitamin / Medicine", intervalMinutes: 720, dailyGoal: 2)
        ]
    }

    public func load() -> PockerHubState {
        lock.lock()
        defer { lock.unlock() }
        var state = loadUnlocked()
        normalizeDailyCounters(&state)
        return state
    }

    public func save(_ state: PockerHubState) {
        lock.lock()
        defer { lock.unlock() }
        saveUnlocked(state)
    }

    public func setModuleEnabled(_ module: PockerModule, enabled: Bool) -> [ModulePreference] {
        lock.lock()
        defer { lock.unlock() }
        var state = loadUnlocked()
        if let idx = state.modulePrefs.firstIndex(where: { $0.module == module }) {
            state.modulePrefs[idx].isEnabled = enabled
        } else {
            state.modulePrefs.append(ModulePreference(module: module, isEnabled: enabled))
        }
        saveUnlocked(state)
        return state.modulePrefs
    }

    public func moveModule(at index: Int, direction: Int) -> [ModulePreference] {
        lock.lock()
        defer { lock.unlock() }
        var state = loadUnlocked()
        let target = index + direction
        guard state.modulePrefs.indices.contains(index),
              state.modulePrefs.indices.contains(target) else {
            return state.modulePrefs
        }
        state.modulePrefs.swapAt(index, target)
        saveUnlocked(state)
        return state.modulePrefs
    }

    // MARK: - Private

    private func loadUnlocked() -> PockerHubState {
        guard let data = try? Data(contentsOf: fileURL),
              var decoded = try? decoder.decode(PockerHubState.self, from: data) else {
            return PockerHubState()
        }
        // Ensure any newly added module cases appear in prefs
        let existing = Set(decoded.modulePrefs.map(\.module))
        for m in PockerModule.allCases where !existing.contains(m) {
            decoded.modulePrefs.append(ModulePreference(module: m, isEnabled: true))
        }
        return decoded
    }

    private func saveUnlocked(_ state: PockerHubState) {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? encoder.encode(state) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func normalizeDailyCounters(_ state: inout PockerHubState) {
        let today = WellnessItem.todayKey()
        var changed = false
        for i in state.wellness.indices where state.wellness[i].lastResetDay != today {
            state.wellness[i].completedToday = 0
            state.wellness[i].lastResetDay = today
            changed = true
        }
        if changed { saveUnlocked(state) }
    }
}
