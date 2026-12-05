import AppKit
import Contacts
import EventKit
import Foundation
@preconcurrency import UserNotifications

/// Connects Pocker to macOS Calendar (Meetings), Apple Reminders, Apple Contacts (Birthdays), and Apple Notes.
public final class AppleIntegrationsService: @unchecked Sendable {
    private let eventStore = EKEventStore()
    private let contactStore = CNContactStore()

    public init() {}

    // MARK: - Authorization Status

    public var hasCalendarAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    public var hasRemindersAccess: Bool {
        EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    public var hasContactsAccess: Bool {
        CNContactStore.authorizationStatus(for: .contacts) == .authorized
    }

    public func requestCalendarAccess() async -> Bool {
        (try? await eventStore.requestFullAccessToEvents()) ?? false
    }

    public func requestRemindersAccess() async -> Bool {
        (try? await eventStore.requestFullAccessToReminders()) ?? false
    }

    public func requestContactsAccess() async -> Bool {
        (try? await contactStore.requestAccess(for: .contacts)) ?? false
    }

    // MARK: - Meetings (Apple Calendar)

    public func fetchUpcomingMeetings(hoursAhead: Double = 24) -> [MeetingEntry] {
        guard hasCalendarAccess else { return [] }
        let start = Date().addingTimeInterval(-300) // include meetings started <= 5 min ago
        let end = Date().addingTimeInterval(hoursAhead * 3600)
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = eventStore.events(matching: predicate)
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }

        return events.map { ev in
            MeetingEntry(
                id: ev.eventIdentifier ?? UUID().uuidString,
                title: ev.title ?? "Meeting",
                startDate: ev.startDate,
                endDate: ev.endDate,
                joinURL: extractJoinURL(from: ev),
                calendarName: ev.calendar.title
            )
        }
    }

    private func extractJoinURL(from event: EKEvent) -> URL? {
        if let url = event.url { return url }
        let combined = (event.location ?? "") + "\n" + (event.notes ?? "")
        let pattern = #"https://[^\s<>"']*(?:zoom\.us|meet\.google\.com|teams\.microsoft\.com|webex\.com)[^\s<>"']*"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: combined, range: NSRange(combined.startIndex..., in: combined)),
              let range = Range(match.range, in: combined) else {
            return nil
        }
        return URL(string: String(combined[range]))
    }

    // MARK: - Apple Reminders

    public func fetchAppleReminders() async -> [ReminderEntry] {
        guard hasRemindersAccess else { return [] }
        let predicate = eventStore.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { cont in
            eventStore.fetchReminders(matching: predicate) { reminders in
                let mapped = (reminders ?? []).map { rem in
                    ReminderEntry(
                        id: rem.calendarItemIdentifier,
                        title: rem.title ?? "Reminder",
                        dueDate: rem.dueDateComponents?.date,
                        isCompleted: rem.isCompleted,
                        listName: rem.calendar.title,
                        isFromAppleReminders: true
                    )
                }
                cont.resume(returning: mapped)
            }
        }
    }

    @discardableResult
    public func createAppleReminder(title: String, dueDate: Date? = nil) -> Bool {
        guard hasRemindersAccess, let defaultCal = eventStore.defaultCalendarForNewReminders() else {
            return false
        }
        let rem = EKReminder(eventStore: eventStore)
        rem.title = title
        rem.calendar = defaultCal
        if let dueDate {
            rem.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
        }
        do {
            try eventStore.save(rem, commit: true)
            return true
        } catch {
            return false
        }
    }

    public func completeAppleReminder(id: String) -> Bool {
        guard hasRemindersAccess,
              let item = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
            return false
        }
        item.isCompleted = true
        do {
            try eventStore.save(item, commit: true)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Apple Contacts Birthdays

    public func fetchContactBirthdays() -> [BirthdayEntry] {
        guard hasContactsAccess else { return [] }
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactBirthdayKey as CNKeyDescriptor
        ]
        let req = CNContactFetchRequest(keysToFetch: keys)
        var results: [BirthdayEntry] = []
        try? contactStore.enumerateContacts(with: req) { contact, _ in
            guard let bday = contact.birthday, let month = bday.month, let day = bday.day else { return }
            let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            guard !name.isEmpty else { return }
            results.append(BirthdayEntry(
                id: "contact-\(contact.identifier)",
                name: name,
                month: month,
                day: day,
                isFromContacts: true
            ))
        }
        return results
    }

    // MARK: - Apple Notes Integration

    public func exportToAppleNotes(title: String, body: String) {
        let escapedTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
        let escapedBody = body.replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "<br>")
        let script = """
        tell application "Notes"
            activate
            tell account "iCloud"
                make new note at folder "Notes" with properties {body:"<h1>\(escapedTitle)</h1><p>\(escapedBody)</p>"}
            end tell
        end tell
        """
        if let appleScript = NSAppleScript(source: script) {
            var err: NSDictionary?
            appleScript.executeAndReturnError(&err)
        }
    }

    // MARK: - Notifications

    public func scheduleNotification(id: String, title: String, body: String, at date: Date? = nil) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger: UNNotificationTrigger?
        if let date, date.timeIntervalSinceNow > 5 {
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        } else {
            trigger = nil
        }

        let req = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(req)
    }

    /// Schedules repeating daily notifications for Water (ml + active hours + weekdays),
    /// Medicine (exact times + weekdays), and Stand-Up breaks (work hours + work weekdays).
    public func syncWellnessNotifications(for items: [WellnessItem]) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let oldIds = requests.map(\.identifier).filter { $0.hasPrefix("wellness-") }
            center.removePendingNotificationRequests(withIdentifiers: oldIds)

            var scheduledCount = 0
            let maxTotal = 50 // Leave headroom under macOS 64-notification limit for reminders, meetings, birthdays, cycle

            // Prioritize Medicine (exact times) first, then distribute interval slots across Water & Stand-Up
            let meds = items.filter { $0.isEnabled && $0.kind == .medicine }
            let others = items.filter { $0.isEnabled && $0.kind != .medicine }

            func buildRequests(for item: WellnessItem) -> [UNNotificationRequest] {
                let slots = item.dailyNotificationSlots()
                let days = Set(item.activeWeekdays)
                guard !days.isEmpty else { return [] }
                let targetDays: [Int?] = days.count == 7 ? [nil] : days.sorted().map { Optional($0) }
                var built: [UNNotificationRequest] = []

                for (idx, slot) in slots.enumerated() {
                    for wd in targetDays {
                        let content = UNMutableNotificationContent()
                        switch item.kind {
                        case .water:
                            content.title = "Hydration Reminder"
                            content.body = "Drink \(item.servingML) ml of water (\(item.completedML)/\(item.dailyGoalML) ml today)."
                        case .medicine:
                            content.title = "Medicine Reminder"
                            content.body = "Time to take: \(item.title)"
                        case .standUp:
                            content.title = "Stand Up & Stretch"
                            content.body = "Step away from your desk for 2–3 minutes (\(item.title))."
                        }
                        content.sound = .default

                        var comps = DateComponents()
                        comps.hour = slot.hour
                        comps.minute = slot.minute
                        if let wd { comps.weekday = wd }
                        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                        let suffix = wd.map { "d\($0)" } ?? "all"
                        built.append(UNNotificationRequest(identifier: "wellness-\(item.id)-\(idx)-\(suffix)", content: content, trigger: trigger))
                    }
                }
                return built
            }

            for med in meds {
                for req in buildRequests(for: med) {
                    guard scheduledCount < maxTotal else { return }
                    center.add(req)
                    scheduledCount += 1
                }
            }

            // Round-robin across Water & Stand-Up so neither starves the other
            let queues = others.map { buildRequests(for: $0) }
            var index = 0
            while scheduledCount < maxTotal {
                var addedAny = false
                for qIdx in queues.indices where index < queues[qIdx].count {
                    guard scheduledCount < maxTotal else { return }
                    center.add(queues[qIdx][index])
                    scheduledCount += 1
                    addedAny = true
                }
                if !addedAny { break }
                index += 1
            }
        }
    }

    public func syncCycleNotification(summary: CycleSummary?, config: CycleConfig) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["cycle-upcoming"])
        guard config.notificationsEnabled, let summary else { return }

        let notifyDate = Calendar.current.date(byAdding: .day, value: -max(0, config.notifyDaysBefore), to: summary.nextPeriodDate)
        guard let notifyDate, notifyDate > Date() else { return }

        var comps = Calendar.current.dateComponents([.year, .month, .day], from: notifyDate)
        comps.hour = 9
        comps.minute = 0
        let content = UNMutableNotificationContent()
        content.title = "Cycle Reminder"
        content.body = config.notifyDaysBefore == 0
            ? "Your estimated cycle starts around today."
            : "Your next cycle is estimated in \(config.notifyDaysBefore) days (\(CycleAnalyzer.shortDate(summary.nextPeriodDate)))."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        center.add(UNNotificationRequest(identifier: "cycle-upcoming", content: content, trigger: trigger))
    }

    public func syncReminderNotifications(reminders: [ReminderEntry]) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let oldIds = requests.map(\.identifier).filter { $0.hasPrefix("reminder-") }
            center.removePendingNotificationRequests(withIdentifiers: oldIds)

            let now = Date()
            let upcoming = reminders
                .filter { !$0.isCompleted && ($0.dueDate ?? .distantPast) > now }
                .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
                .prefix(6)

            for rem in upcoming {
                guard let due = rem.dueDate else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Reminder Due"
                content.body = rem.title
                content.sound = .default
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                center.add(UNNotificationRequest(identifier: "reminder-\(rem.id)", content: content, trigger: trigger))
            }
        }
    }

    public func syncBirthdayNotifications(birthdays: [BirthdayEntry]) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let oldIds = requests.map(\.identifier).filter { $0.hasPrefix("birthday-") }
            center.removePendingNotificationRequests(withIdentifiers: oldIds)

            let upcoming = birthdays.filter { $0.daysUntilNext() <= 7 }.prefix(5)
            for bday in upcoming {
                let content = UNMutableNotificationContent()
                content.title = bday.daysUntilNext() == 0 ? "Birthday Today" : "Upcoming Birthday"
                content.body = bday.daysUntilNext() == 0
                    ? "Wish \(bday.name) a happy birthday!"
                    : "\(bday.name)'s birthday is \(bday.displayCountdown())."
                content.sound = .default

                var comps = DateComponents()
                comps.month = bday.month
                comps.day = bday.day
                comps.hour = 9
                comps.minute = 0
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                center.add(UNNotificationRequest(identifier: "birthday-\(bday.id)", content: content, trigger: trigger))
            }
        }
    }

    public func notificationAuthorizationStatus() async -> UNAuthorizationStatus {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return .notDetermined }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    public func sendTestNotification() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "PocketDock Notifications Active"
            content.body = "Water, Medicine, Stand-Up, Reminders, and Birthdays will alert you here."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            center.add(UNNotificationRequest(identifier: "pocketdock-test-\(UUID().uuidString)", content: content, trigger: trigger))
        }
    }
}
