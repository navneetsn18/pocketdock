import Foundation

public struct PockerHubState: Codable, Sendable {
    public var modulePrefs: [ModulePreference]
    public var notes: [QuickNote]
    public var wellness: [WellnessItem]
    public var birthdays: [BirthdayEntry]
    public var localReminders: [ReminderEntry]
    public var cycleConfig: CycleConfig
    public var cycleLogs: [CycleLog]

    public init(
        modulePrefs: [ModulePreference] = ModulePreference.defaultList,
        notes: [QuickNote] = [],
        wellness: [WellnessItem] = PockerHubStore.defaultWellness(),
        birthdays: [BirthdayEntry] = [],
        localReminders: [ReminderEntry] = [],
        cycleConfig: CycleConfig = CycleConfig(),
        cycleLogs: [CycleLog] = []
    ) {
        self.modulePrefs = modulePrefs
        self.notes = notes
        self.wellness = wellness
        self.birthdays = birthdays
        self.localReminders = localReminders
        self.cycleConfig = cycleConfig
        self.cycleLogs = cycleLogs
    }

    enum CodingKeys: String, CodingKey {
        case modulePrefs, notes, wellness, birthdays, localReminders, cycleConfig, cycleLogs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        modulePrefs = try c.decodeIfPresent([ModulePreference].self, forKey: .modulePrefs) ?? ModulePreference.defaultList
        notes = try c.decodeIfPresent([QuickNote].self, forKey: .notes) ?? []
        wellness = try c.decodeIfPresent([WellnessItem].self, forKey: .wellness) ?? PockerHubStore.defaultWellness()
        birthdays = try c.decodeIfPresent([BirthdayEntry].self, forKey: .birthdays) ?? []
        localReminders = try c.decodeIfPresent([ReminderEntry].self, forKey: .localReminders) ?? []
        cycleConfig = try c.decodeIfPresent(CycleConfig.self, forKey: .cycleConfig) ?? CycleConfig()
        cycleLogs = try c.decodeIfPresent([CycleLog].self, forKey: .cycleLogs) ?? []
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
        let localTarget = base.appendingPathComponent("PocketDock", isDirectory: true).appendingPathComponent("hub.json")

        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: OrderStore.appGroupIdentifier) {
            let groupDir = groupURL.appendingPathComponent("PocketDock", isDirectory: true)
            let groupTarget = groupDir.appendingPathComponent("hub.json")
            if !FileManager.default.fileExists(atPath: groupTarget.path) {
                let source = FileManager.default.fileExists(atPath: localTarget.path)
                    ? localTarget
                    : base.appendingPathComponent("Pocker", isDirectory: true).appendingPathComponent("hub.json")
                if FileManager.default.fileExists(atPath: source.path) {
                    try? FileManager.default.createDirectory(at: groupDir, withIntermediateDirectories: true)
                    try? FileManager.default.copyItem(at: source, to: groupTarget)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: groupTarget.path)
                }
            }
            return groupTarget
        }

        if !FileManager.default.fileExists(atPath: localTarget.path) {
            let legacy = base.appendingPathComponent("Pocker", isDirectory: true).appendingPathComponent("hub.json")
            if FileManager.default.fileExists(atPath: legacy.path) {
                try? FileManager.default.createDirectory(at: localTarget.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? FileManager.default.copyItem(at: legacy, to: localTarget)
            }
        }
        return localTarget
    }

    public static func defaultWellness() -> [WellnessItem] {
        [
            WellnessItem(
                kind: .water,
                title: "Hydration Goal",
                intervalMinutes: 60,
                dailyGoal: 10,
                servingML: 250,
                dailyGoalML: 2500,
                activeStartHour: 9,
                activeEndHour: 22
            ),
            WellnessItem(
                kind: .medicine,
                title: "Daily Vitamin / Medicine",
                intervalMinutes: 720,
                dailyGoal: 2,
                scheduledTimes: ["09:00", "21:00"]
            ),
            WellnessItem(
                kind: .standUp,
                title: "Stand Up & Stretch (2 min)",
                intervalMinutes: 45,
                dailyGoal: 8,
                activeStartHour: 9,
                activeEndHour: 19
            )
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
        if !decoded.wellness.contains(where: { $0.kind == .standUp }) {
            decoded.wellness.append(
                WellnessItem(kind: .standUp, title: "Stand Up & Stretch (2 min)", intervalMinutes: 45, dailyGoal: 8, activeStartHour: 9, activeEndHour: 19)
            )
        }
        return decoded
    }

    private func saveUnlocked(_ state: PockerHubState) {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? encoder.encode(state) {
            try? data.write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }
    }

    private func normalizeDailyCounters(_ state: inout PockerHubState) {
        let today = WellnessItem.todayKey()
        var changed = false
        for i in state.wellness.indices where state.wellness[i].lastResetDay != today {
            state.wellness[i].completedToday = 0
            state.wellness[i].completedML = 0
            state.wellness[i].lastResetDay = today
            changed = true
        }
        if changed { saveUnlocked(state) }
    }
}

public struct WidgetExtrasSnapshot: Codable, Sendable {
    public var contactBirthdays: [BirthdayEntry]
    public var appleReminders: [ReminderEntry]
    public var upcomingMeetings: [MeetingEntry]

    public init(
        contactBirthdays: [BirthdayEntry] = [],
        appleReminders: [ReminderEntry] = [],
        upcomingMeetings: [MeetingEntry] = []
    ) {
        self.contactBirthdays = contactBirthdays
        self.appleReminders = appleReminders
        self.upcomingMeetings = upcomingMeetings
    }
}

extension PockerHubStore {
    public static func defaultExtrasSnapshotURL() -> URL {
        defaultFileURL().deletingLastPathComponent().appendingPathComponent("extras_snapshot.json")
    }

    public static func saveExtrasSnapshot(_ snapshot: WidgetExtrasSnapshot, to url: URL = defaultExtrasSnapshotURL()) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public static func loadExtrasSnapshot(from url: URL = defaultExtrasSnapshotURL()) -> WidgetExtrasSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetExtrasSnapshot.self, from: data)
    }
}
