import Foundation

public enum PockerModule: String, CaseIterable, Codable, Identifiable, Sendable {
    case orders
    case meetings
    case reminders
    case notes
    case wellness
    case birthdays
    case cycle

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .orders: return "Orders"
        case .meetings: return "Meetings"
        case .reminders: return "Reminders"
        case .notes: return "Notes"
        case .wellness: return "Health"
        case .birthdays: return "Birthdays"
        case .cycle: return "Cycle"
        }
    }

    public var iconName: String {
        switch self {
        case .orders: return "shippingbox"
        case .meetings: return "video"
        case .reminders: return "checklist"
        case .notes: return "note.text"
        case .wellness: return "drop"
        case .birthdays: return "gift"
        case .cycle: return "heart.circle"
        }
    }
}

public struct ModulePreference: Codable, Identifiable, Equatable, Sendable {
    public var id: String { module.rawValue }
    public var module: PockerModule
    public var isEnabled: Bool

    public init(module: PockerModule, isEnabled: Bool = true) {
        self.module = module
        self.isEnabled = isEnabled
    }

    public static var defaultList: [ModulePreference] {
        PockerModule.allCases.map { ModulePreference(module: $0, isEnabled: true) }
    }
}
