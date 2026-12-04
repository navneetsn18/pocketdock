import SwiftUI
import UserNotifications

@main
struct PockerApp: App {
    @State private var vm = PockerViewModel()

    init() {
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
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
