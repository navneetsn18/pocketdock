import PocketDockCore
import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var vm: PockerViewModel
    @FocusState private var searchFocused: Bool

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "2.0.0"
    }

    var body: some View {
        VStack(spacing: 12) {
            headerBar

            if vm.showSettings {
                settingsCard
            } else {
                moduleStrip

                switch vm.selectedModule {
                case .orders:
                    if !vm.isGmailConnected {
                        gmailLoginGate
                    } else {
                        kpiRow
                        deliveriesCard
                        searchBar
                    }
                case .meetings:
                    MeetingsModuleView(vm: vm)
                case .reminders:
                    RemindersModuleView(vm: vm)
                case .notes:
                    NotesModuleView(vm: vm)
                case .wellness:
                    WellnessModuleView(vm: vm)
                case .birthdays:
                    BirthdaysModuleView(vm: vm)
                case .cycle:
                    CycleModuleView(vm: vm)
                }
            }
        }
        .padding(16)
        .frame(width: 428)
        .background(.ultraThinMaterial)
        .onKeyPress(characters: .init(charactersIn: "k")) { press in
            if vm.selectedModule == .orders && vm.isGmailConnected && press.modifiers.contains(.command) {
                searchFocused = true
                return .handled
            }
            return .ignored
        }
    }

    // MARK: - Dynamic User-Ordered Module Strip

    private var moduleStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(vm.enabledModules) { mod in
                    let active = vm.selectedModule == mod
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            vm.selectedModule = mod
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mod.iconName)
                                .font(.system(size: 10, weight: .medium))
                            Text(mod.title)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(active ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(active ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Strict Gmail Login Gate

    private var gmailLoginGate: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sign in with Google")
                    .font(.system(size: 14, weight: .semibold))
                Text("Connect your Gmail to automatically track orders, tracking IDs, and delivery updates.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let err = vm.errorMessage {
                Text(err)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                Task { await vm.connectGmail() }
            } label: {
                HStack(spacing: 8) {
                    if vm.isSigningIn {
                        ProgressView()
                            .controlSize(.small)
                        Text("Waiting for Google...")
                            .fontWeight(.medium)
                    } else {
                        Image(systemName: "envelope.badge.shield.half.filled")
                        Text("Sign in with Google")
                            .fontWeight(.medium)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .disabled(vm.isSigningIn)
        }
        .padding(16)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            HStack(spacing: 7) {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 9, height: 9)
                Text("PocketDock")
                    .font(.system(size: 14, weight: .semibold))
                Text(vm.isGmailConnected ? "Live" : "Ready")
                    .font(.system(size: 12))
                    .foregroundStyle(vm.isGmailConnected ? .green : .secondary)
                Text("v\(appVersion)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 10) {
                if vm.selectedModule == .orders && vm.isGmailConnected {
                    Button {
                        vm.addManualOrder()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .help("Add manual order")
                }

                Button {
                    Task { await vm.syncNow() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .rotationEffect(.degrees(vm.isSyncing ? 360 : 0))
                        .animation(vm.isSyncing ? .linear(duration: 0.8).repeatForever(autoreverses: false) : .default, value: vm.isSyncing)
                }
                .buttonStyle(.plain)
                .help("Sync all modules")

                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        vm.showSettings.toggle()
                    }
                } label: {
                    Image(systemName: vm.showSettings ? "xmark" : "gearshape")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.plain)
                .help("Settings & Modules")
            }
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - 3-Tile Bento KPI Row

    private var kpiRow: some View {
        HStack(spacing: 8) {
            kpiCard(title: "Arriving", value: "\(vm.arrivingTodayCount)", trailing: AnyView(
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Live")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.green)
                    Spacer(minLength: 0)
                    Text("Today")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            ))

            kpiCard(title: "In Transit", value: "\(vm.inTransitCount)", trailing: AnyView(
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array([6, 9, 7, 11, 8, 14, 18].enumerated()), id: \.offset) { idx, h in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(idx == 6 ? Color.orange : Color.secondary.opacity(0.35))
                            .frame(width: 3, height: CGFloat(h))
                    }
                }
            ))

            kpiCard(title: "Review", value: "\(vm.reviewCount)", trailing: AnyView(
                RoundedRectangle(cornerRadius: 999)
                    .fill(Color.orange.opacity(0.85))
                    .frame(width: 34, height: 4)
            ))
        }
    }

    private func kpiCard(title: String, value: String, trailing: AnyView) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack(alignment: .bottom) {
                Text(value)
                    .font(.system(size: 20, weight: .semibold, design: .monospaced))
                Spacer()
                trailing
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 13))
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Active Deliveries Tree Card

    private var deliveriesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 4) {
                    Button {
                        vm.showArchive = false
                    } label: {
                        Text("Active \(vm.activeOrders.count)")
                            .font(.system(size: 11, weight: vm.showArchive ? .regular : .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(vm.showArchive ? Color.clear : Color.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)

                    Button {
                        vm.showArchive = true
                    } label: {
                        Text("Archive \(vm.archivedOrders.count)")
                            .font(.system(size: 11, weight: vm.showArchive ? .semibold : .regular))
                            .foregroundStyle(vm.showArchive ? .primary : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(vm.showArchive ? Color.primary.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text(vm.lastSyncText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            if let err = vm.errorMessage {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            if vm.filteredOrders.isEmpty {
                VStack(spacing: 6) {
                    Text("No active deliveries yet")
                        .font(.system(size: 12, weight: .medium))
                    Text("Click ↻ to sync recent order emails from Gmail or + to add one manually.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(vm.filteredOrders) { order in
                            orderRow(order)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minHeight: 220, maxHeight: 300)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func orderRow(_ order: OrderRecord) -> some View {
        let isSelected = vm.selectedOrderId == order.id
        let isEditing = vm.editingOrderId == order.id

        return SwipeableOrderRow(
            order: order,
            isSelected: isSelected,
            isEditing: isEditing,
            statusColor: statusColor(order.status),
            onToggleSelect: {
                withAnimation(.easeOut(duration: 0.16)) {
                    vm.selectedOrderId = isSelected ? nil : order.id
                    if !isSelected { vm.editingOrderId = nil }
                }
            },
            onMarkDelivered: {
                withAnimation(.easeOut(duration: 0.18)) {
                    vm.markAsDelivered(id: order.id)
                }
            },
            onDelete: {
                withAnimation(.easeOut(duration: 0.18)) {
                    vm.deleteOrder(id: order.id)
                }
            },
            expandedContent: {
                if isEditing {
                    AnyView(InlineOrderEditor(order: order) { item, merchant, orderNum, carrier, tracking, status, eta in
                        vm.saveManualEdit(
                            orderId: order.id,
                            itemName: item,
                            merchant: merchant,
                            orderNumber: orderNum,
                            carrier: carrier,
                            trackingNumber: tracking,
                            status: status,
                            etaText: eta
                        )
                    } onDelete: {
                        vm.deleteOrder(id: order.id)
                    } onCancel: {
                        vm.editingOrderId = nil
                    })
                } else {
                    AnyView(treeDetailSubCard(order))
                }
            }
        )
    }

    private func treeDetailSubCard(_ order: OrderRecord) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(order.carrier.isEmpty ? "Courier" : order.carrier) · \(order.status.displayTitle)")
                    .font(.system(size: 11, weight: .medium))
                Text("\(order.trackingNumber.isEmpty ? "No AWB yet" : order.trackingNumber) · #\(order.orderNumber.isEmpty ? "—" : order.orderNumber)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                vm.markAsDelivered(id: order.id)
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.green)
                    .frame(width: 24, height: 24)
                    .background(Color.green.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Mark as Delivered")

            Button {
                vm.editingOrderId = order.id
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 10, weight: .medium))
                    .frame(width: 24, height: 24)
                    .background(Color.primary.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Edit details (locks field)")

            Button {
                vm.deleteOrder(id: order.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.red)
                    .frame(width: 24, height: 24)
                    .background(Color.red.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Delete order")

            Button {
                vm.openTracking(for: order)
            } label: {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                    .frame(width: 24, height: 24)
                    .background(Color.primary, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(order.trackingNumber.isEmpty && order.trackingURL.isEmpty)
            .help("Open live carrier tracking")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField("Filter by store, item, or AWB...", text: $vm.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .focused($searchFocused)
            Text("⌘K")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Settings

    private var settingsCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Modules & Priority Order")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("v\(appVersion)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 5) {
                    ForEach(Array(vm.hubState.modulePrefs.enumerated()), id: \.element.id) { index, pref in
                        HStack(spacing: 8) {
                            Image(systemName: pref.module.iconName)
                                .font(.system(size: 11))
                                .frame(width: 16)
                            Text(pref.module.title)
                                .font(.system(size: 11, weight: .medium))
                            Spacer()
                            Button {
                                vm.moveModule(at: index, direction: -1)
                            } label: {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.plain)
                            .disabled(index == 0)

                            Button {
                                vm.moveModule(at: index, direction: 1)
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10))
                            }
                            .buttonStyle(.plain)
                            .disabled(index == vm.hubState.modulePrefs.count - 1)

                            Toggle("", isOn: Binding(
                                get: { pref.isEnabled },
                                set: { vm.toggleModule(pref.module, enabled: $0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    }
                }

                Divider()

                Text("Apple App Connections")
                    .font(.system(size: 12, weight: .semibold))

                HStack(spacing: 6) {
                    Button(vm.hasCalendarAccess ? "Calendar ✓" : "Calendar") {
                        Task { await vm.requestCalendarAccess() }
                    }
                    .controlSize(.small)
                    Button(vm.hasRemindersAccess ? "Reminders ✓" : "Reminders") {
                        Task { await vm.requestRemindersAccess() }
                    }
                    .controlSize(.small)
                    Button(vm.hasContactsAccess ? "Contacts ✓" : "Contacts") {
                        Task { await vm.requestContactsAccess() }
                    }
                    .controlSize(.small)
                }

                Divider()

                Text("Connected Gmail Accounts")
                    .font(.system(size: 12, weight: .semibold))

                VStack(spacing: 6) {
                    ForEach(vm.connectedAccounts) { acc in
                        HStack {
                            Text(acc.email)
                                .font(.system(size: 11, design: .monospaced))
                            Spacer()
                            Button("Remove") {
                                vm.removeAccount(email: acc.email)
                            }
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }

                    Button {
                        Task { await vm.connectGmail() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle")
                            Text(vm.isSigningIn ? "Waiting for Google..." : "Add Gmail Account")
                        }
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(vm.isSigningIn)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Ship24 API Key (Optional — BlueDart/Shadowfax/Delhivery)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    SecureField("apik_...", text: $vm.ship24ApiKey)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                }

                HStack {
                    Text("Notifications")
                        .font(.system(size: 11, weight: .medium))
                    Text(vm.notificationAuthorized ? "Allowed" : "Enable in System Settings")
                        .font(.system(size: 10))
                        .foregroundStyle(vm.notificationAuthorized ? .green : .orange)
                    Spacer()
                    Button("Send Test") { vm.sendTestNotification() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                HStack {
                    if vm.isGmailConnected {
                        Button("Disconnect") { vm.disconnectGmail() }
                        Button("Clear & Re-sync") {
                            Task { await vm.resetAndResync() }
                        }
                    }
                    Spacer()
                    Button("Done") { vm.saveSettings() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.top, 2)
            }
            .padding(14)
        }
        .frame(maxHeight: 460)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
    }

    private func carrierBadge(_ order: OrderRecord) -> some View {
        let color: Color = switch order.carrierCode {
        case "BD", "SF": .blue
        case "AZ": .orange
        default: order.status == .needsReview ? .orange : .green
        }
        return Text(order.carrierCode)
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .frame(width: 22, height: 22)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(color.opacity(0.28), lineWidth: 1))
    }

    private func statusColor(_ status: OrderStatus) -> Color {
        switch status {
        case .outForDelivery, .delivered: return .green
        case .cancelled: return .red
        case .needsReview: return .orange
        case .ordered, .inTransit: return .secondary
        }
    }
}

private struct SwipeableOrderRow: View {
    let order: OrderRecord
    let isSelected: Bool
    let isEditing: Bool
    let statusColor: Color
    let onToggleSelect: () -> Void
    let onMarkDelivered: () -> Void
    let onDelete: () -> Void
    let expandedContent: () -> AnyView

    @State private var dragOffset: CGFloat = 0
    @State private var isHovering: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                // Swipe reveal background (Right = Delivered, Left = Delete)
                HStack {
                    if dragOffset > 8 && !order.status.isArchived {
                        Label("Delivered", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.leading, 8)
                    }
                    Spacer()
                    if dragOffset < -8 {
                        Label("Delete", systemImage: "trash.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.red)
                            .padding(.trailing, 8)
                    }
                }

                // Foreground row
                HStack(spacing: 9) {
                    rowBadge

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(order.itemName)
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            if !order.lockedFields.isEmpty {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text("\(order.merchant) · \(order.carrier.isEmpty ? "Pending" : order.carrier)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    if isHovering {
                        HStack(spacing: 5) {
                            if !order.status.isArchived {
                                Button(action: onMarkDelivered) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.green)
                                        .frame(width: 20, height: 20)
                                        .background(Color.green.opacity(0.16), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .help("Mark Delivered")
                            }
                            Button(action: onDelete) {
                                Image(systemName: "trash")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.red)
                                    .frame(width: 20, height: 20)
                                    .background(Color.red.opacity(0.14), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .help("Delete Order")
                        }
                    } else {
                        Text(order.displayETA())
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(order.displayETA() == "Today" ? .green : statusColor)
                    }
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 4)
                .background(Color.clear)
                .contentShape(Rectangle())
                .offset(x: dragOffset)
                .onTapGesture(perform: onToggleSelect)
                .gesture(
                    DragGesture(minimumDistance: 14)
                        .onChanged { value in
                            if abs(value.translation.width) > abs(value.translation.height) {
                                dragOffset = max(-84, min(84, value.translation.width))
                            }
                        }
                        .onEnded { value in
                            if value.translation.width > 56 && !order.status.isArchived {
                                onMarkDelivered()
                            } else if value.translation.width < -56 {
                                onDelete()
                            }
                            withAnimation(.easeOut(duration: 0.18)) {
                                dragOffset = 0
                            }
                        }
                )
            }
            .clipped()
            .onHover { hovering in
                isHovering = hovering
            }

            if isSelected {
                HStack(spacing: 10) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.14))
                        .frame(width: 1.5)
                        .padding(.leading, 10)

                    expandedContent()
                }
            }
        }
    }

    private var rowBadge: some View {
        let color: Color = switch order.carrierCode {
        case "BD", "SF": .blue
        case "AZ": .orange
        default: order.status == .needsReview ? .orange : .green
        }
        return Text(order.carrierCode)
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .frame(width: 22, height: 22)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(color.opacity(0.28), lineWidth: 1))
    }
}

private struct InlineOrderEditor: View {
    @State private var itemName: String
    @State private var merchant: String
    @State private var orderNumber: String
    @State private var carrier: String
    @State private var trackingNumber: String
    @State private var status: OrderStatus
    @State private var etaText: String
    @State private var etaDate: Date = Date()

    let onSave: (String, String, String, String, String, OrderStatus, String) -> Void
    let onDelete: () -> Void
    let onCancel: () -> Void

    init(
        order: OrderRecord,
        onSave: @escaping (String, String, String, String, String, OrderStatus, String) -> Void,
        onDelete: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        _itemName = State(initialValue: order.itemName)
        _merchant = State(initialValue: order.merchant)
        _orderNumber = State(initialValue: order.orderNumber)
        _carrier = State(initialValue: order.carrier)
        _trackingNumber = State(initialValue: order.trackingNumber)
        _status = State(initialValue: order.status)
        _etaText = State(initialValue: order.etaText)
        _etaDate = State(initialValue: order.parsedETADate() ?? Date())
        self.onSave = onSave
        self.onDelete = onDelete
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Item name", text: $itemName)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11))
            HStack(spacing: 6) {
                TextField("Store", text: $merchant)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                TextField("Order #", text: $orderNumber)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
            }
            HStack(spacing: 6) {
                TextField("Carrier (BlueDart, Shadowfax...)", text: $carrier)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                TextField("AWB / Tracking #", text: $trackingNumber)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
            }
            HStack(spacing: 6) {
                Picker("Status", selection: $status) {
                    ForEach(OrderStatus.allCases, id: \.self) { s in
                        Text(s.displayTitle).tag(s)
                    }
                }
                .labelsHidden()
                .font(.system(size: 11))

                DatePicker("", selection: $etaDate, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .onChange(of: etaDate) { _, newDate in
                        etaText = Self.formatETA(newDate)
                    }

                TextField("ETA", text: $etaText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
            }
            HStack {
                Button("Delete", role: .destructive, action: onDelete)
                    .font(.system(size: 10))
                Spacer()
                Button("Cancel", action: onCancel)
                    .font(.system(size: 10))
                Button("Save & Lock") {
                    onSave(itemName, merchant, orderNumber, carrier, trackingNumber, status, etaText)
                }
                .buttonStyle(.borderedProminent)
                .font(.system(size: 10))
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    private static func formatETA(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }
}
