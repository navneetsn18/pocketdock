import SwiftUI
import UserNotifications

@main
struct ParcelApp: App {
    @State private var vm = ParcelViewModel()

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
                Image(systemName: "shippingbox.fill")
                if vm.activeMenuBarCount > 0 {
                    Text("\(vm.activeMenuBarCount)")
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
