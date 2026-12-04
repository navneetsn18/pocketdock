import Foundation

public struct QuickNote: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var body: String
    public var updatedAt: Date

    public init(id: String = UUID().uuidString, title: String, body: String = "", updatedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.body = body
        self.updatedAt = updatedAt
    }
}

public enum WellnessKind: String, Codable, CaseIterable, Sendable {
    case water
    case medicine
    case standUp

    public var title: String {
        switch self {
        case .water: return "Water"
        case .medicine: return "Medicine"
        case .standUp: return "Stand Up"
        }
    }

    public var iconName: String {
        switch self {
        case .water: return "drop.fill"
        case .medicine: return "pills.fill"
        case .standUp: return "figure.stand"
        }
    }
}

public struct WellnessItem: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var kind: WellnessKind
    public var title: String
    public var intervalMinutes: Int
    public var dailyGoal: Int
    public var completedToday: Int
    /// Hydration ml tracking (used when kind == .water)
    public var servingML: Int
    public var dailyGoalML: Int
    public var completedML: Int
    /// Exact daily times in "HH:mm" (used when kind == .medicine)
    public var scheduledTimes: [String]
    /// Active hours window (0-23); supports overnight schedules when activeEndHour < activeStartHour (e.g. 11 -> 3).
    public var activeStartHour: Int
    public var activeEndHour: Int
    /// Calendar weekdays (1 = Sun ... 7 = Sat) when notifications are active.
    public var activeWeekdays: [Int]
    public var lastResetDay: String
    public var lastCompletedAt: Date?
    public var isEnabled: Bool

    public static let allWeekdays = [1, 2, 3, 4, 5, 6, 7]
    public static let workWeekdays = [2, 3, 4, 5, 6]

    public init(
        id: String = UUID().uuidString,
        kind: WellnessKind,
        title: String,
        intervalMinutes: Int = 60,
        dailyGoal: Int = 8,
        completedToday: Int = 0,
        servingML: Int = 250,
        dailyGoalML: Int = 2500,
        completedML: Int = 0,
        scheduledTimes: [String] = [],
        activeStartHour: Int = 9,
        activeEndHour: Int = 21,
        activeWeekdays: [Int]? = nil,
        lastResetDay: String = WellnessItem.todayKey(),
        lastCompletedAt: Date? = nil,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.intervalMinutes = intervalMinutes
        self.dailyGoal = dailyGoal
        self.completedToday = completedToday
        self.servingML = servingML
        self.dailyGoalML = dailyGoalML
        self.completedML = completedML
        self.scheduledTimes = scheduledTimes
        self.activeStartHour = activeStartHour
        self.activeEndHour = activeEndHour
        self.activeWeekdays = activeWeekdays ?? (kind == .standUp ? Self.workWeekdays : Self.allWeekdays)
        self.lastResetDay = lastResetDay
        self.lastCompletedAt = lastCompletedAt
        self.isEnabled = isEnabled
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, title, intervalMinutes, dailyGoal, completedToday
        case servingML, dailyGoalML, completedML, scheduledTimes
        case activeStartHour, activeEndHour, activeWeekdays
        case lastResetDay, lastCompletedAt, isEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(WellnessKind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        intervalMinutes = try c.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 60
        dailyGoal = try c.decodeIfPresent(Int.self, forKey: .dailyGoal) ?? 8
        completedToday = try c.decodeIfPresent(Int.self, forKey: .completedToday) ?? 0
        servingML = try c.decodeIfPresent(Int.self, forKey: .servingML) ?? 250
        dailyGoalML = try c.decodeIfPresent(Int.self, forKey: .dailyGoalML) ?? 2500
        completedML = try c.decodeIfPresent(Int.self, forKey: .completedML) ?? 0
        scheduledTimes = try c.decodeIfPresent([String].self, forKey: .scheduledTimes) ?? []
        activeStartHour = try c.decodeIfPresent(Int.self, forKey: .activeStartHour) ?? 9
        activeEndHour = try c.decodeIfPresent(Int.self, forKey: .activeEndHour) ?? 21
        activeWeekdays = try c.decodeIfPresent([Int].self, forKey: .activeWeekdays)
            ?? (kind == .standUp ? Self.workWeekdays : Self.allWeekdays)
        lastResetDay = try c.decodeIfPresent(String.self, forKey: .lastResetDay) ?? Self.todayKey()
        lastCompletedAt = try c.decodeIfPresent(Date.self, forKey: .lastCompletedAt)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }

    public static func todayKey(from date: Date = Date()) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    public var nextDueDate: Date {
        let base = lastCompletedAt ?? Date()
        return base.addingTimeInterval(TimeInterval(max(5, intervalMinutes) * 60))
    }

    /// Generates daily (hour, minute) notification slots inside [activeStartHour, activeEndHour],
    /// including overnight wrap-around schedules (e.g. 11:00 AM -> 3:00 AM).
    public func dailyNotificationSlots() -> [(hour: Int, minute: Int)] {
        guard isEnabled, !activeWeekdays.isEmpty else { return [] }
        if kind == .medicine && !scheduledTimes.isEmpty {
            return scheduledTimes.compactMap { str in
                let parts = str.split(separator: ":").compactMap { Int($0) }
                guard parts.count == 2 else { return nil }
                return (parts[0], parts[1])
            }
        }
        let step = max(15, intervalMinutes)
        let sHour = max(0, min(23, activeStartHour))
        let eHour = max(0, min(23, activeEndHour))
        let startMin = sHour * 60
        let endMin = eHour * 60
        let totalSpan = eHour >= sHour ? (endMin - startMin) : ((24 * 60 - startMin) + endMin)

        var slots: [(Int, Int)] = []
        var offset = 0
        while offset <= totalSpan && slots.count < 24 {
            let minuteOfDay = (startMin + offset) % (24 * 60)
            slots.append((minuteOfDay / 60, minuteOfDay % 60))
            offset += step
        }
        return slots
    }

    public static func formatHour(_ hour: Int) -> String {
        let h = ((hour % 24) + 24) % 24
        if h == 0 { return "12 AM" }
        if h < 12 { return "\(h) AM" }
        if h == 12 { return "12 PM" }
        return "\(h - 12) PM"
    }
}

public struct BirthdayEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var month: Int
    public var day: Int
    public var isFromContacts: Bool

    public init(id: String = UUID().uuidString, name: String, month: Int, day: Int, isFromContacts: Bool = false) {
        self.id = id
        self.name = name
        self.month = month
        self.day = day
        self.isFromContacts = isFromContacts
    }

    public func daysUntilNext(from now: Date = Date(), calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: now)
        let year = calendar.component(.year, from: today)
        var comps = DateComponents(year: year, month: month, day: day)
        guard var target = calendar.date(from: comps) else { return 999 }
        if target < today {
            comps.year = year + 1
            target = calendar.date(from: comps) ?? target
        }
        return calendar.dateComponents([.day], from: today, to: target).day ?? 999
    }

    public func displayCountdown(from now: Date = Date()) -> String {
        let days = daysUntilNext(from: now)
        if days == 0 { return "Today" }
        if days == 1 { return "Tomorrow" }
        let df = DateFormatter()
        df.dateFormat = "MMM d"
        if let d = Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day)) {
            return df.string(from: d)
        }
        return "\(month)/\(day)"
    }
}

public struct MeetingEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var startDate: Date
    public var endDate: Date
    public var joinURL: URL?
    public var calendarName: String

    public init(id: String, title: String, startDate: Date, endDate: Date, joinURL: URL? = nil, calendarName: String = "Calendar") {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.joinURL = joinURL
        self.calendarName = calendarName
    }
}

public struct ReminderEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var dueDate: Date?
    public var isCompleted: Bool
    public var listName: String
    public var isFromAppleReminders: Bool

    public init(
        id: String = UUID().uuidString,
        title: String,
        dueDate: Date? = nil,
        isCompleted: Bool = false,
        listName: String = "Pocker",
        isFromAppleReminders: Bool = false
    ) {
        self.id = id
        self.title = title
        self.dueDate = dueDate
        self.isCompleted = isCompleted
        self.listName = listName
        self.isFromAppleReminders = isFromAppleReminders
    }
}
