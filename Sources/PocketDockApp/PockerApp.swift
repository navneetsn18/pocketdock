import SwiftUI
import UserNotifications
import WidgetKit

private final class PocketDockNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
}

@main
struct PockerApp: App {
    @State private var vm = PockerViewModel()
    private let notificationDelegate = PocketDockNotificationDelegate()

    init() {
        if Bundle.main.bundleURL.pathExtension == "app" {
            let center = UNUserNotificationCenter.current()
            center.delegate = notificationDelegate
            center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                if granted {
                    Task { @MainActor in
                        NotificationCenter.default.post(name: .pocketDockNotificationsAuthorized, object: nil)
                    }
                }
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(vm: vm)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: vm.menuBarIconName)
                if vm.menuBarBadgeCount > 0 {
                    Text("\(vm.menuBarBadgeCount)")
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
