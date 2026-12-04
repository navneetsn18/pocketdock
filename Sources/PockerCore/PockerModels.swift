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

    public var title: String {
        switch self {
        case .water: return "Water"
        case .medicine: return "Medicine"
        }
    }

    public var iconName: String {
        switch self {
        case .water: return "drop.fill"
        case .medicine: return "pills.fill"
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
    public var lastResetDay: String
    public var lastCompletedAt: Date?
    public var isEnabled: Bool

    public init(
        id: String = UUID().uuidString,
        kind: WellnessKind,
        title: String,
        intervalMinutes: Int = 60,
        dailyGoal: Int = 8,
        completedToday: Int = 0,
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
        self.lastResetDay = lastResetDay
        self.lastCompletedAt = lastCompletedAt
        self.isEnabled = isEnabled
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

public struct MeetingEntry: Identifiable, Equatable, Sendable {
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
