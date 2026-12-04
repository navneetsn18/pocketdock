import Darwin
import PocketDockCore
import SwiftUI
import WidgetKit

// MARK: - Shared Timeline Entry & Provider

struct PocketDockEntry: TimelineEntry {
    let date: Date
    let orders: [OrderRecord]
    let hubState: PockerHubState
    let cycleSummary: CycleSummary?

    var enabledModules: Set<PockerModule> {
        Set(hubState.modulePrefs.filter(\.isEnabled).map(\.module))
    }

    var waterItem: WellnessItem? {
        hubState.wellness.first(where: { $0.kind == .water })
    }

    var medicineItems: [WellnessItem] {
        hubState.wellness.filter { $0.kind == .medicine && $0.isEnabled }
    }

    var standupItem: WellnessItem? {
        hubState.wellness.first(where: { $0.kind == .standUp && $0.isEnabled })
    }

    var openReminders: [ReminderEntry] {
        hubState.localReminders.filter { !$0.isCompleted }
    }

    var upcomingBirthdays: [BirthdayEntry] {
        hubState.birthdays.sorted { $0.daysUntilNext() < $1.daysUntilNext() }
    }
}

struct PocketDockTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> PocketDockEntry {
        let sampleOrders = [
            OrderRecord(
                itemName: "Minimalist Vitamin C Serum",
                merchant: "Minimalist",
                status: .outForDelivery,
                carrier: "Shadowfax",
                etaText: "Today"
            ),
            OrderRecord(
                itemName: "Better Together Pack",
                merchant: "Angry Toast",
                status: .inTransit,
                carrier: "Delhivery",
                etaText: "Tomorrow"
            )
        ]
        let sampleHub = PockerHubState()
        return PocketDockEntry(
            date: Date(),
            orders: sampleOrders,
            hubState: sampleHub,
            cycleSummary: nil
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (PocketDockEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PocketDockEntry>) -> Void) {
        let entry = loadEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func sharedSupportDirectory() -> URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            let realHome = URL(fileURLWithPath: String(cString: dir), isDirectory: true)
            return realHome
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Application Support", isDirectory: true)
                .appendingPathComponent("PocketDock", isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("PocketDock", isDirectory: true)
    }

    private func loadEntry() -> PocketDockEntry {
        let supportDir = sharedSupportDirectory()
        let orderStore = try? OrderStore(databaseURL: supportDir.appendingPathComponent("pocketdock.sqlite"))
        let activeOrders = (try? orderStore?.listOrders().filter { $0.status != .delivered }) ?? []

        let hubStore = PockerHubStore(fileURL: supportDir.appendingPathComponent("hub.json"))
        let hubState = hubStore.load()
        let cycleSummary = CycleAnalyzer.analyze(
            logs: hubState.cycleLogs,
            config: hubState.cycleConfig
        )

        return PocketDockEntry(
            date: Date(),
            orders: activeOrders,
            hubState: hubState,
            cycleSummary: cycleSummary
        )
    }
}

// MARK: - Shared Styling

private enum WidgetTheme {
    static let backgroundGradient = LinearGradient(
        colors: [
            Color(red: 0.08, green: 0.09, blue: 0.14),
            Color(red: 0.12, green: 0.13, blue: 0.21)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cardFill = Color.white.opacity(0.07)
    static let cardBorder = Color.white.opacity(0.11)
    static let accentCyan = Color(red: 0.30, green: 0.80, blue: 0.98)
    static let accentEmerald = Color(red: 0.25, green: 0.88, blue: 0.58)
    static let accentRose = Color(red: 0.96, green: 0.42, blue: 0.58)
    static let accentAmber = Color(red: 0.98, green: 0.72, blue: 0.28)
}

private struct BentoTile<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(WidgetTheme.cardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(WidgetTheme.cardBorder, lineWidth: 1)
                    )
            )
    }
}

private struct RingProgress: View {
    let progress: Double
    let color: Color
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
    }
}

// MARK: - 1. PocketDock Overview Widget

struct PocketDockOverviewWidget: Widget {
    let kind = "PocketDockOverviewWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PocketDockTimelineProvider()) { entry in
            PocketDockOverviewView(entry: entry)
        }
        .configurationDisplayName("PocketDock Overview")
        .description("At-a-glance Bento dashboard of deliveries, hydration, wellness, and cycle.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct PocketDockOverviewView: View {
    @Environment(\.widgetFamily) var family
    let entry: PocketDockEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallBody
            case .systemLarge:
                largeBody
            default:
                mediumBody
            }
        }
        .containerBackground(for: .widget) {
            WidgetTheme.backgroundGradient
        }
    }

    private var smallBody: some View {
        let water = entry.waterItem
        let waterProgress = water.map { Double($0.completedML) / Double(max($0.dailyGoalML, 1)) } ?? 0
        let topOrder = entry.orders.first

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("PocketDock", systemImage: "shippingbox.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if entry.enabledModules.contains(.cycle), let cycle = entry.cycleSummary {
                    Text("D\(cycle.cycleDay)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetTheme.accentRose)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(WidgetTheme.accentRose.opacity(0.18), in: Capsule())
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                RingProgress(progress: waterProgress, color: WidgetTheme.accentCyan, lineWidth: 5)
                    .frame(width: 38, height: 38)
                    .overlay {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(WidgetTheme.accentCyan)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(entry.orders.count) Active")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text(topOrder?.displayETA() ?? "All delivered")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(topOrder?.status == .outForDelivery ? WidgetTheme.accentEmerald : .white.opacity(0.65))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if let water {
                HStack {
                    Text("\(water.completedML)/\(water.dailyGoalML) mL")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(WidgetTheme.accentCyan)
                    Spacer()
                    if let standup = entry.standupItem {
                        Text("\(standup.completedToday)/\(standup.dailyGoal) stand")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
        }
        .padding(2)
    }

    private var mediumBody: some View {
        let water = entry.waterItem
        let waterProgress = water.map { Double($0.completedML) / Double(max($0.dailyGoalML, 1)) } ?? 0

        return HStack(spacing: 10) {
            BentoTile {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("DELIVERIES")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(WidgetTheme.accentEmerald)
                        Spacer()
                        Text("\(entry.orders.count)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }

                    if entry.orders.isEmpty {
                        Spacer()
                        Text("All caught up")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("No active parcels")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer()
                    } else {
                        ForEach(entry.orders.prefix(2)) { order in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(order.status == .outForDelivery ? WidgetTheme.accentEmerald : WidgetTheme.accentCyan)
                                    .frame(width: 6, height: 6)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(order.itemName)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(order.displayETA())
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }

            BentoTile {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("WELLNESS")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(WidgetTheme.accentCyan)
                        Spacer()
                        if entry.enabledModules.contains(.cycle), let cycle = entry.cycleSummary {
                            Text("Day \(cycle.cycleDay)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(WidgetTheme.accentRose)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(WidgetTheme.accentRose.opacity(0.18), in: Capsule())
                        }
                    }

                    HStack(spacing: 8) {
                        RingProgress(progress: waterProgress, color: WidgetTheme.accentCyan, lineWidth: 4.5)
                            .frame(width: 32, height: 32)
                            .overlay {
                                Image(systemName: "drop.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(WidgetTheme.accentCyan)
                            }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(water.map { "\($0.completedML) mL" } ?? "Hydration")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                            Text(water.map { "Goal \($0.dailyGoalML) mL" } ?? "Not set")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }

                    Spacer(minLength: 0)

                    HStack(spacing: 6) {
                        if let standup = entry.standupItem {
                            Label("\(standup.completedToday)/\(standup.dailyGoal)", systemImage: "figure.stand")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(WidgetTheme.accentAmber)
                        }
                        Spacer()
                        Text("\(entry.openReminders.count) tasks")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
        }
    }

    private var largeBody: some View {
        VStack(spacing: 10) {
            mediumBody
                .frame(height: 132)

            HStack(spacing: 10) {
                BentoTile {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("REMINDERS & NOTES")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(WidgetTheme.accentAmber)
                        if entry.openReminders.isEmpty && entry.hubState.notes.isEmpty {
                            Text("No pending tasks or notes")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.55))
                        } else {
                            ForEach(entry.openReminders.prefix(3)) { rem in
                                HStack(spacing: 6) {
                                    Image(systemName: "circle")
                                        .font(.system(size: 9))
                                        .foregroundStyle(WidgetTheme.accentAmber)
                                    Text(rem.title)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                }
                            }
                            if let note = entry.hubState.notes.first {
                                HStack(spacing: 6) {
                                    Image(systemName: "note.text")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.white.opacity(0.6))
                                    Text(note.title.isEmpty ? note.body : note.title)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.75))
                                        .lineLimit(1)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }

                if entry.enabledModules.contains(.cycle), let cycle = entry.cycleSummary {
                    BentoTile {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("CYCLE")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(WidgetTheme.accentRose)
                            Text("Day \(cycle.cycleDay)")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                            Text(cycle.phase.rawValue.capitalized)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(WidgetTheme.accentRose)
                            Spacer(minLength: 0)
                            Text(cycle.daysUntilNextPeriod >= 0 ? "Next in \(cycle.daysUntilNextPeriod)d" : "Period window")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                } else {
                    BentoTile {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("BIRTHDAYS")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(WidgetTheme.accentRose)
                            if let bday = entry.upcomingBirthdays.first {
                                Text(bday.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(bday.displayCountdown())
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(WidgetTheme.accentRose)
                            } else {
                                Text("No upcoming birthdays")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 2. Deliveries Widget

struct PocketDockDeliveriesWidget: Widget {
    let kind = "PocketDockDeliveriesWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PocketDockTimelineProvider()) { entry in
            PocketDockDeliveriesView(entry: entry)
        }
        .configurationDisplayName("PocketDock Deliveries")
        .description("Track active parcels, couriers, and live ETAs on your desktop.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct PocketDockDeliveriesView: View {
    @Environment(\.widgetFamily) var family
    let entry: PocketDockEntry

    var body: some View {
        Group {
            if family == .systemSmall {
                smallView
            } else {
                mediumView
            }
        }
        .containerBackground(for: .widget) {
            WidgetTheme.backgroundGradient
        }
    }

    private var smallView: some View {
        let top = entry.orders.first
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(top?.status == .outForDelivery ? "OUT TODAY" : "INCOMING")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(top?.status == .outForDelivery ? WidgetTheme.accentEmerald : WidgetTheme.accentCyan)
                Spacer()
                Text(top?.carrierCode ?? "PD")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(WidgetTheme.accentCyan)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(WidgetTheme.accentCyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
            }
            Spacer()
            Text(top?.itemName ?? "No Active Orders")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(top?.merchant ?? "Gmail synced")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            Spacer()
            HStack {
                Text(top?.displayETA() ?? "—")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WidgetTheme.accentEmerald)
                Spacer()
                if entry.orders.count > 1 {
                    Text("+\(entry.orders.count - 1) more")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Incoming Deliveries", systemImage: "shippingbox.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(entry.orders.count) active")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(WidgetTheme.accentEmerald)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(WidgetTheme.accentEmerald.opacity(0.16), in: Capsule())
            }

            if entry.orders.isEmpty {
                Spacer()
                Text("Everything has been delivered.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
            } else {
                ForEach(entry.orders.prefix(3)) { order in
                    HStack(spacing: 8) {
                        Text(order.carrierCode)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(WidgetTheme.accentCyan)
                            .frame(width: 24, height: 24)
                            .background(WidgetTheme.accentCyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))

                        VStack(alignment: .leading, spacing: 1) {
                            Text(order.itemName)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(order.carrier) · \(order.status.displayTitle)")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(order.displayETA())
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(order.status == .outForDelivery || order.displayETA() == "Today" ? WidgetTheme.accentEmerald : .white.opacity(0.75))
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 3. Wellness & Hydration Widget

struct PocketDockWellnessWidget: Widget {
    let kind = "PocketDockWellnessWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PocketDockTimelineProvider()) { entry in
            PocketDockWellnessView(entry: entry)
        }
        .configurationDisplayName("PocketDock Wellness")
        .description("Track daily hydration, medicine reminders, and stand-up breaks.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct PocketDockWellnessView: View {
    @Environment(\.widgetFamily) var family
    let entry: PocketDockEntry

    var body: some View {
        let water = entry.waterItem
        let progress = water.map { Double($0.completedML) / Double(max($0.dailyGoalML, 1)) } ?? 0

        Group {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("HYDRATION")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(WidgetTheme.accentCyan)
                        Spacer()
                        Text("\(Int(min(progress, 1) * 100))%")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    HStack(spacing: 10) {
                        RingProgress(progress: progress, color: WidgetTheme.accentCyan, lineWidth: 6)
                            .frame(width: 44, height: 44)
                            .overlay {
                                Image(systemName: "drop.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(WidgetTheme.accentCyan)
                            }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(water.map { "\($0.completedML) mL" } ?? "0 mL")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                            Text(water.map { "of \($0.dailyGoalML) mL" } ?? "Goal unset")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    Spacer()
                    if let standup = entry.standupItem {
                        HStack {
                            Image(systemName: "figure.stand")
                                .foregroundStyle(WidgetTheme.accentAmber)
                            Text("Stand-Up \(standup.completedToday)/\(standup.dailyGoal)")
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .font(.system(size: 10, weight: .medium))
                    }
                }
            } else {
                HStack(spacing: 12) {
                    BentoTile {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("WATER")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(WidgetTheme.accentCyan)
                            Spacer()
                            HStack(spacing: 10) {
                                RingProgress(progress: progress, color: WidgetTheme.accentCyan, lineWidth: 5)
                                    .frame(width: 40, height: 40)
                                    .overlay {
                                        Image(systemName: "drop.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(WidgetTheme.accentCyan)
                                    }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(water.map { "\($0.completedML) mL" } ?? "0 mL")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text(water.map { "/ \($0.dailyGoalML) mL" } ?? "")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                            }
                            Spacer()
                        }
                    }

                    BentoTile {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("ROUTINE")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(WidgetTheme.accentAmber)
                            if let standup = entry.standupItem {
                                HStack {
                                    Image(systemName: "figure.stand")
                                        .foregroundStyle(WidgetTheme.accentAmber)
                                    Text("Stand-Up")
                                        .foregroundStyle(.white)
                                    Spacer()
                                    Text("\(standup.completedToday)/\(standup.dailyGoal)")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(WidgetTheme.accentAmber)
                                }
                                .font(.system(size: 11))
                            }
                            ForEach(entry.medicineItems.prefix(2)) { med in
                                HStack {
                                    Image(systemName: "pills.fill")
                                        .foregroundStyle(WidgetTheme.accentRose)
                                    Text(med.title)
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(med.completedToday)/\(med.dailyGoal)")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(WidgetTheme.accentRose)
                                }
                                .font(.system(size: 11))
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
        .containerBackground(for: .widget) {
            WidgetTheme.backgroundGradient
        }
    }
}

// MARK: - 4. Cycle & Focus Widget

struct PocketDockCycleFocusWidget: Widget {
    let kind = "PocketDockCycleFocusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PocketDockTimelineProvider()) { entry in
            PocketDockCycleFocusView(entry: entry)
        }
        .configurationDisplayName("PocketDock Cycle & Focus")
        .description("View your cycle phase, upcoming reminders, and quick notes.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct PocketDockCycleFocusView: View {
    @Environment(\.widgetFamily) var family
    let entry: PocketDockEntry

    var body: some View {
        Group {
            if family == .systemSmall {
                smallView
            } else {
                mediumView
            }
        }
        .containerBackground(for: .widget) {
            WidgetTheme.backgroundGradient
        }
    }

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("CYCLE")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(WidgetTheme.accentRose)
                Spacer()
                Image(systemName: "heart.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(WidgetTheme.accentRose)
            }
            Spacer()
            if let cycle = entry.cycleSummary {
                Text("Day \(cycle.cycleDay)")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Text(cycle.phase.rawValue.capitalized)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WidgetTheme.accentRose)
                Spacer()
                Text(cycle.daysUntilNextPeriod >= 0 ? "Next in \(cycle.daysUntilNextPeriod)d" : "Period window")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.65))
            } else {
                Text("Log Cycle")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Text("Open PocketDock to add your first entry")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
            }
        }
    }

    private var mediumView: some View {
        HStack(spacing: 10) {
            BentoTile {
                smallView
            }
            BentoTile {
                VStack(alignment: .leading, spacing: 6) {
                    Text("FOCUS & NOTES")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(WidgetTheme.accentCyan)
                    if entry.openReminders.isEmpty && entry.hubState.notes.isEmpty {
                        Spacer()
                        Text("Clear slate")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("No open reminders")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer()
                    } else {
                        ForEach(entry.openReminders.prefix(2)) { rem in
                            HStack(spacing: 5) {
                                Image(systemName: "circle")
                                    .font(.system(size: 9))
                                    .foregroundStyle(WidgetTheme.accentAmber)
                                Text(rem.title)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                            }
                        }
                        if let note = entry.hubState.notes.first {
                            HStack(spacing: 5) {
                                Image(systemName: "note.text")
                                    .font(.system(size: 9))
                                    .foregroundStyle(WidgetTheme.accentCyan)
                                Text(note.title.isEmpty ? note.body : note.title)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

// MARK: - Widget Bundle Entry Point

@main
struct PocketDockWidgetBundle: WidgetBundle {
    var body: some Widget {
        PocketDockOverviewWidget()
        PocketDockDeliveriesWidget()
        PocketDockWellnessWidget()
        PocketDockCycleFocusWidget()
    }
}
