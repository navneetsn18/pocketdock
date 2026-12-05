import AppIntents
import OSLog
import PocketDockCore
import SwiftUI
import WidgetKit

// MARK: - Interactive AppIntents

struct LogWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Water Intake"
    static let description = IntentDescription("Logs one serving of water in PocketDock.")

    func perform() async throws -> some IntentResult {
        let store = PockerHubStore()
        var state = store.load()
        if let idx = state.wellness.firstIndex(where: { $0.kind == .water }) {
            let serving = max(state.wellness[idx].servingML, 250)
            state.wellness[idx].completedML += serving
            state.wellness[idx].completedToday += 1
            state.wellness[idx].lastCompletedAt = Date()
            store.save(state)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct LogStandUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Stand-Up Break"
    static let description = IntentDescription("Logs a stand-up break in PocketDock.")

    func perform() async throws -> some IntentResult {
        let store = PockerHubStore()
        var state = store.load()
        if let idx = state.wellness.firstIndex(where: { $0.kind == .standUp }) {
            state.wellness[idx].completedToday += 1
            state.wellness[idx].lastCompletedAt = Date()
            store.save(state)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct LogMedicineIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Medicine"
    static let description = IntentDescription("Marks a medicine dose as taken in PocketDock.")

    @Parameter(title: "Medicine ID")
    var itemId: String

    init() {
        self.itemId = ""
    }

    init(itemId: String) {
        self.itemId = itemId
    }

    func perform() async throws -> some IntentResult {
        let store = PockerHubStore()
        var state = store.load()
        if let idx = state.wellness.firstIndex(where: { $0.id == itemId }) {
            state.wellness[idx].completedToday += 1
            state.wellness[idx].lastCompletedAt = Date()
            store.save(state)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct CompleteReminderIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Reminder"
    static let description = IntentDescription("Marks a PocketDock reminder as completed.")

    @Parameter(title: "Reminder ID")
    var reminderId: String

    init() {
        self.reminderId = ""
    }

    init(reminderId: String) {
        self.reminderId = reminderId
    }

    func perform() async throws -> some IntentResult {
        let store = PockerHubStore()
        var state = store.load()
        if let idx = state.localReminders.firstIndex(where: { $0.id == reminderId }) {
            state.localReminders[idx].isCompleted = true
            store.save(state)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct RefreshWidgetsIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh PocketDock Widgets"
    static let description = IntentDescription("Refreshes PocketDock widget timelines.")

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

enum WidgetPageStore {
    private static let key = "deliveries_page_index"

    static func currentPage() -> Int {
        let defaults = UserDefaults(suiteName: OrderStore.appGroupIdentifier) ?? .standard
        return max(0, defaults.integer(forKey: key))
    }

    static func setPage(_ page: Int) {
        let defaults = UserDefaults(suiteName: OrderStore.appGroupIdentifier) ?? .standard
        defaults.set(max(0, page), forKey: key)
    }
}

struct NextDeliveriesPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Deliveries Page"
    static let description = IntentDescription("Shows the next page of deliveries in the PocketDock widget.")

    func perform() async throws -> some IntentResult {
        WidgetPageStore.setPage(WidgetPageStore.currentPage() + 1)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct PrevDeliveriesPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Previous Deliveries Page"
    static let description = IntentDescription("Shows the previous page of deliveries in the PocketDock widget.")

    func perform() async throws -> some IntentResult {
        WidgetPageStore.setPage(max(0, WidgetPageStore.currentPage() - 1))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Configurable Widget Intents & Options

enum WidgetAccentTheme: String, AppEnum {
    case ocean, emerald, rose, amber

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Accent Theme"
    static let caseDisplayRepresentations: [WidgetAccentTheme: DisplayRepresentation] = [
        .ocean: "Ocean Cyan",
        .emerald: "Emerald Green",
        .rose: "Rose Pink",
        .amber: "Warm Amber"
    ]

    var color: Color {
        switch self {
        case .ocean: return WidgetTheme.accentCyan
        case .emerald: return WidgetTheme.accentEmerald
        case .rose: return WidgetTheme.accentRose
        case .amber: return WidgetTheme.accentAmber
        }
    }
}

enum DeliveriesFilter: String, AppEnum {
    case allActive, arrivingToday, outForDelivery, arrivingSoon

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Order Filter"
    static let caseDisplayRepresentations: [DeliveriesFilter: DisplayRepresentation] = [
        .allActive: "All Active",
        .arrivingToday: "Arriving Today Only",
        .outForDelivery: "Out for Delivery Only",
        .arrivingSoon: "Arriving Today / Tomorrow"
    ]
}

enum WellnessFocus: String, AppEnum {
    case all, hydrationOnly, routineOnly

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Wellness Focus"
    static let caseDisplayRepresentations: [WellnessFocus: DisplayRepresentation] = [
        .all: "All Wellness",
        .hydrationOnly: "Hydration Only",
        .routineOnly: "Stand-Up & Medicine"
    ]
}

enum CycleFocusMode: String, AppEnum {
    case both, cycleOnly, focusOnly, discreet

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Display Mode"
    static let caseDisplayRepresentations: [CycleFocusMode: DisplayRepresentation] = [
        .both: "Cycle + Reminders & Notes",
        .cycleOnly: "Cycle Only",
        .focusOnly: "Reminders & Notes Only",
        .discreet: "Discreet (Hide Cycle Phase)"
    ]
}

struct OverviewWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Configure Overview"
    static let description = IntentDescription("Choose which PocketDock modules appear on the Overview widget.")

    @Parameter(title: "Show Deliveries", default: true)
    var showDeliveries: Bool

    @Parameter(title: "Show Hydration", default: true)
    var showHydration: Bool

    @Parameter(title: "Show Stand-Up & Tasks", default: true)
    var showRoutine: Bool

    @Parameter(title: "Show Cycle Badge", default: true)
    var showCycle: Bool

    @Parameter(title: "Accent Theme", default: .ocean)
    var theme: WidgetAccentTheme
}

struct DeliveriesWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Configure Deliveries"
    static let description = IntentDescription("Filter which deliveries are shown.")

    @Parameter(title: "Filter", default: .allActive)
    var filter: DeliveriesFilter

    @Parameter(title: "Show Courier Code", default: true)
    var showCourierCode: Bool
}

struct WellnessWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Configure Wellness"
    static let description = IntentDescription("Choose what wellness metrics to display.")

    @Parameter(title: "Focus", default: .all)
    var focus: WellnessFocus
}

struct CycleFocusWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Configure Cycle & Focus"
    static let description = IntentDescription("Choose between Cycle, Focus, or Discreet mode.")

    @Parameter(title: "Mode", default: .both)
    var mode: CycleFocusMode
}

// MARK: - Shared Timeline Entry & Data Loader

struct PocketDockEntry: TimelineEntry {
    let date: Date
    let orders: [OrderRecord]
    let hubState: PockerHubState
    let extras: WidgetExtrasSnapshot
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
        (extras.appleReminders + hubState.localReminders).filter { !$0.isCompleted }
    }

    var upcomingBirthdays: [BirthdayEntry] {
        (extras.contactBirthdays + hubState.birthdays).sorted { $0.daysUntilNext() < $1.daysUntilNext() }
    }

    private static let logger = Logger(subsystem: "com.pocketdock.app.widgets", category: "data")

    static func loadCurrent() -> PocketDockEntry {
        let hubURL = PockerHubStore.defaultFileURL()
        let hubStore = PockerHubStore(fileURL: hubURL)
        let hubState = hubStore.load()
        let cycleSummary = CycleAnalyzer.analyze(
            logs: hubState.cycleLogs,
            config: hubState.cycleConfig
        )

        var allOrders: [OrderRecord] = []
        if let snapshot = OrderStore.loadOrdersSnapshot() {
            allOrders = snapshot
        } else {
            let dbURL = OrderStore.defaultDatabaseURL()
            if let orderStore = try? OrderStore(databaseURL: dbURL),
               let loaded = try? orderStore.listOrders() {
                allOrders = loaded
            }
        }

        let extras = PockerHubStore.loadExtrasSnapshot() ?? WidgetExtrasSnapshot()
        let activeOrders = allOrders
            .filter { $0.status != .delivered && $0.status != .cancelled }
            .sorted { etaSortRank($0) < etaSortRank($1) }
        logger.notice("Loaded widget data active=\(activeOrders.count) total=\(allOrders.count) hub=\(hubURL.path, privacy: .public) wellness=\(hubState.wellness.count) bdays=\(extras.contactBirthdays.count + hubState.birthdays.count)")

        return PocketDockEntry(
            date: Date(),
            orders: activeOrders,
            hubState: hubState,
            extras: extras,
            cycleSummary: cycleSummary
        )
    }

    private static func etaSortRank(_ order: OrderRecord) -> (Int, String) {
        let eta = order.displayETA()
        if order.status == .outForDelivery { return (0, eta) }
        if eta == "Today" { return (1, eta) }
        if eta == "Tomorrow" { return (2, eta) }
        if !order.etaText.isEmpty { return (3, order.etaText) }
        return (4, order.itemName)
    }

    static func sample() -> PocketDockEntry {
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
        return PocketDockEntry(
            date: Date(),
            orders: sampleOrders,
            hubState: PockerHubState(),
            extras: WidgetExtrasSnapshot(),
            cycleSummary: nil
        )
    }
}

struct OverviewProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PocketDockConfigurableEntry<OverviewWidgetConfigIntent> {
        .init(date: Date(), data: .sample(), config: OverviewWidgetConfigIntent())
    }

    func snapshot(for configuration: OverviewWidgetConfigIntent, in context: Context) async -> PocketDockConfigurableEntry<OverviewWidgetConfigIntent> {
        .init(date: Date(), data: .loadCurrent(), config: configuration)
    }

    func timeline(for configuration: OverviewWidgetConfigIntent, in context: Context) async -> Timeline<PocketDockConfigurableEntry<OverviewWidgetConfigIntent>> {
        let entry = PocketDockConfigurableEntry(date: Date(), data: .loadCurrent(), config: configuration)
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(next))
    }
}

struct DeliveriesProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PocketDockConfigurableEntry<DeliveriesWidgetConfigIntent> {
        .init(date: Date(), data: .sample(), config: DeliveriesWidgetConfigIntent())
    }

    func snapshot(for configuration: DeliveriesWidgetConfigIntent, in context: Context) async -> PocketDockConfigurableEntry<DeliveriesWidgetConfigIntent> {
        .init(date: Date(), data: .loadCurrent(), config: configuration)
    }

    func timeline(for configuration: DeliveriesWidgetConfigIntent, in context: Context) async -> Timeline<PocketDockConfigurableEntry<DeliveriesWidgetConfigIntent>> {
        let entry = PocketDockConfigurableEntry(date: Date(), data: .loadCurrent(), config: configuration)
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(next))
    }
}

struct WellnessProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PocketDockConfigurableEntry<WellnessWidgetConfigIntent> {
        .init(date: Date(), data: .sample(), config: WellnessWidgetConfigIntent())
    }

    func snapshot(for configuration: WellnessWidgetConfigIntent, in context: Context) async -> PocketDockConfigurableEntry<WellnessWidgetConfigIntent> {
        .init(date: Date(), data: .loadCurrent(), config: configuration)
    }

    func timeline(for configuration: WellnessWidgetConfigIntent, in context: Context) async -> Timeline<PocketDockConfigurableEntry<WellnessWidgetConfigIntent>> {
        let entry = PocketDockConfigurableEntry(date: Date(), data: .loadCurrent(), config: configuration)
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(next))
    }
}

struct CycleFocusProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PocketDockConfigurableEntry<CycleFocusWidgetConfigIntent> {
        .init(date: Date(), data: .sample(), config: CycleFocusWidgetConfigIntent())
    }

    func snapshot(for configuration: CycleFocusWidgetConfigIntent, in context: Context) async -> PocketDockConfigurableEntry<CycleFocusWidgetConfigIntent> {
        .init(date: Date(), data: .loadCurrent(), config: configuration)
    }

    func timeline(for configuration: CycleFocusWidgetConfigIntent, in context: Context) async -> Timeline<PocketDockConfigurableEntry<CycleFocusWidgetConfigIntent>> {
        let entry = PocketDockConfigurableEntry(date: Date(), data: .loadCurrent(), config: configuration)
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(next))
    }
}

struct PocketDockConfigurableEntry<Config>: TimelineEntry {
    let date: Date
    let data: PocketDockEntry
    let config: Config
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

// MARK: - 1. PocketDock Overview Widget (Configurable + Interactive)

struct PocketDockOverviewWidget: Widget {
    let kind = "PocketDockOverviewWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: OverviewWidgetConfigIntent.self,
            provider: OverviewProvider()
        ) { entry in
            PocketDockOverviewView(entry: entry)
        }
        .configurationDisplayName("PocketDock Overview")
        .description("Customizable Bento dashboard with quick hydration & task actions.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

private struct PocketDockOverviewView: View {
    @Environment(\.widgetFamily) var family
    let entry: PocketDockConfigurableEntry<OverviewWidgetConfigIntent>

    private var data: PocketDockEntry { entry.data }
    private var cfg: OverviewWidgetConfigIntent { entry.config }
    private var accent: Color { cfg.theme.color }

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
        let water = data.waterItem
        let waterProgress = water.map { Double($0.completedML) / Double(max($0.dailyGoalML, 1)) } ?? 0
        let topOrder = data.orders.first

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("PocketDock", systemImage: "shippingbox.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if cfg.showCycle, data.enabledModules.contains(.cycle), let cycle = data.cycleSummary {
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
                if cfg.showHydration {
                    RingProgress(progress: waterProgress, color: accent, lineWidth: 5)
                        .frame(width: 38, height: 38)
                        .overlay {
                            Image(systemName: "drop.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(accent)
                        }
                }

                VStack(alignment: .leading, spacing: 2) {
                    if cfg.showDeliveries {
                        Text("\(data.orders.count) Active")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                        Text(topOrder?.displayETA() ?? "All delivered")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(topOrder?.status == .outForDelivery ? WidgetTheme.accentEmerald : .white.opacity(0.65))
                            .lineLimit(1)
                    } else if let water {
                        Text("\(water.completedML) mL")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Goal \(water.dailyGoalML) mL")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
            }

            Spacer(minLength: 0)

            if cfg.showHydration, let water {
                HStack {
                    Text("\(water.completedML)/\(water.dailyGoalML) mL")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(accent)
                    Spacer()
                    Button(intent: LogWaterIntent()) {
                        Text("+\(max(water.servingML, 250))")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(2)
    }

    private var mediumBody: some View {
        let water = data.waterItem
        let waterProgress = water.map { Double($0.completedML) / Double(max($0.dailyGoalML, 1)) } ?? 0

        return HStack(spacing: 10) {
            if cfg.showDeliveries {
                BentoTile {
                    VStack(alignment: .leading, spacing: 4.5) {
                        HStack(spacing: 4) {
                            Text("DELIVERIES")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(WidgetTheme.accentEmerald)
                            Spacer()
                            if data.orders.count > 3 {
                                let totalPages = max(1, (data.orders.count + 2) / 3)
                                let page = min(WidgetPageStore.currentPage(), totalPages - 1)
                                Button(intent: PrevDeliveriesPageIntent()) {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(page > 0 ? .white : .white.opacity(0.3))
                                }
                                .buttonStyle(.plain)
                                Text("\(page + 1)/\(totalPages)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.65))
                                Button(intent: NextDeliveriesPageIntent()) {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(page + 1 < totalPages ? .white : .white.opacity(0.3))
                                }
                                .buttonStyle(.plain)
                            } else {
                                Text("\(data.orders.count)")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white)
                            }
                        }

                        if data.orders.isEmpty {
                            Spacer()
                            Text("All caught up")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("No active parcels")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.55))
                            Spacer()
                        } else {
                            let totalPages = max(1, (data.orders.count + 2) / 3)
                            let page = min(WidgetPageStore.currentPage(), totalPages - 1)
                            let start = page * 3
                            let slice = Array(data.orders.dropFirst(start).prefix(3))
                            ForEach(slice) { order in
                                HStack(alignment: .top, spacing: 6) {
                                    Circle()
                                        .fill(order.status == .outForDelivery || order.displayETA() == "Today" ? WidgetTheme.accentEmerald : accent)
                                        .frame(width: 6, height: 6)
                                        .padding(.top, 4)
                                    VStack(alignment: .leading, spacing: 0.5) {
                                        Text(order.itemName)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        HStack(spacing: 4) {
                                            Text(order.displayETA())
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(order.displayETA() == "Today" || order.status == .outForDelivery ? WidgetTheme.accentEmerald : WidgetTheme.accentCyan)
                                            if !order.carrier.isEmpty {
                                                Text("· \(order.carrier)")
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.white.opacity(0.6))
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }

            if cfg.showHydration || cfg.showRoutine {
                BentoTile {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 4) {
                            Text("WELLNESS")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(accent)
                            Spacer()
                            if cfg.showCycle, data.enabledModules.contains(.cycle), let cycle = data.cycleSummary {
                                Text("D\(cycle.cycleDay)")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(WidgetTheme.accentRose)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(WidgetTheme.accentRose.opacity(0.18), in: Capsule())
                            }
                            if cfg.showHydration, let water {
                                Button(intent: LogWaterIntent()) {
                                    Text("+\(max(water.servingML, 250))")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(.black)
                                        .fixedSize()
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(accent, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if cfg.showHydration {
                            HStack(spacing: 10) {
                                RingProgress(progress: waterProgress, color: accent, lineWidth: 5)
                                    .frame(width: 36, height: 36)
                                    .overlay {
                                        Image(systemName: "drop.fill")
                                            .font(.system(size: 12))
                                            .foregroundStyle(accent)
                                    }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(water.map { "\($0.completedML) mL" } ?? "Hydration")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                    Text(water.map { "Goal \($0.dailyGoalML) mL" } ?? "Not set")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white.opacity(0.65))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                }
                            }
                        }

                        Spacer(minLength: 0)

                        if cfg.showRoutine {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(data.medicineItems.prefix(2)) { med in
                                    Button(intent: LogMedicineIntent(itemId: med.id)) {
                                        HStack(spacing: 5) {
                                            Image(systemName: "pills.fill")
                                                .font(.system(size: 10))
                                                .foregroundStyle(WidgetTheme.accentRose)
                                            Text(med.title)
                                                .font(.system(size: 10.5, weight: .medium))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Spacer(minLength: 2)
                                            Text("\(med.completedToday)/\(med.dailyGoal)")
                                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                .foregroundStyle(WidgetTheme.accentRose)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }

                                HStack(spacing: 6) {
                                    if let standup = data.standupItem {
                                        Button(intent: LogStandUpIntent()) {
                                            Label("Stand \(standup.completedToday)/\(standup.dailyGoal)", systemImage: "figure.stand")
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(WidgetTheme.accentAmber)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Spacer()
                                    Text("\(data.openReminders.count) tasks")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var largeBody: some View {
        VStack(spacing: 10) {
            mediumBody
                .frame(maxHeight: .infinity)

            HStack(spacing: 10) {
                BentoTile {
                    VStack(alignment: .leading, spacing: 4.5) {
                        Text("REMINDERS & NOTES")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(WidgetTheme.accentAmber)
                        if data.openReminders.isEmpty && data.hubState.notes.isEmpty {
                            Text("No pending tasks or notes")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(0.55))
                        } else {
                            ForEach(data.openReminders.prefix(5)) { rem in
                                Button(intent: CompleteReminderIntent(reminderId: rem.id)) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "circle")
                                            .font(.system(size: 10))
                                            .foregroundStyle(WidgetTheme.accentAmber)
                                        Text(rem.title)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                            if data.openReminders.count < 5, let note = data.hubState.notes.first {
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

                if cfg.showCycle, data.enabledModules.contains(.cycle), let cycle = data.cycleSummary {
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
                        VStack(alignment: .leading, spacing: 4.5) {
                            Text("BIRTHDAYS")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(WidgetTheme.accentRose)
                            if data.upcomingBirthdays.isEmpty {
                                Text("No upcoming birthdays")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.55))
                            } else {
                                ForEach(data.upcomingBirthdays.prefix(5)) { bday in
                                    HStack {
                                        Text(bday.name)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text(bday.displayCountdown())
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(WidgetTheme.accentRose)
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 2. Deliveries Widget (Configurable + Interactive Refresh)

struct PocketDockDeliveriesWidget: Widget {
    let kind = "PocketDockDeliveriesWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: DeliveriesWidgetConfigIntent.self,
            provider: DeliveriesProvider()
        ) { entry in
            PocketDockDeliveriesView(entry: entry)
        }
        .configurationDisplayName("PocketDock Deliveries")
        .description("Track active parcels, filter by status, and refresh live ETAs.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct PocketDockDeliveriesView: View {
    @Environment(\.widgetFamily) var family
    let entry: PocketDockConfigurableEntry<DeliveriesWidgetConfigIntent>

    private var filteredOrders: [OrderRecord] {
        switch entry.config.filter {
        case .allActive:
            return entry.data.orders
        case .arrivingToday:
            return entry.data.orders.filter {
                $0.status == .outForDelivery || $0.displayETA() == "Today"
            }
        case .outForDelivery:
            return entry.data.orders.filter { $0.status == .outForDelivery }
        case .arrivingSoon:
            return entry.data.orders.filter {
                $0.status == .outForDelivery || $0.displayETA() == "Today" || $0.displayETA() == "Tomorrow"
            }
        }
    }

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
        let total = filteredOrders.count
        let page = total > 0 ? min(WidgetPageStore.currentPage(), total - 1) : 0
        let top = total > 0 ? filteredOrders[page] : nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(top?.status == .outForDelivery ? "OUT TODAY" : (top?.displayETA() == "Today" ? "TODAY" : "INCOMING"))
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle((top?.status == .outForDelivery || top?.displayETA() == "Today") ? WidgetTheme.accentEmerald : WidgetTheme.accentCyan)
                Spacer()
                if entry.config.showCourierCode {
                    Text(top?.carrierCode ?? "PD")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(WidgetTheme.accentCyan)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(WidgetTheme.accentCyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                }
            }
            Spacer()
            Text(top?.itemName ?? "No Matching Orders")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(top?.merchant ?? "Gmail synced")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            Spacer()
            HStack(spacing: 6) {
                Text(top?.displayETA() ?? "—")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WidgetTheme.accentEmerald)
                Spacer()
                if total > 1 {
                    Button(intent: PrevDeliveriesPageIntent()) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(page > 0 ? .white : .white.opacity(0.3))
                    }
                    .buttonStyle(.plain)
                    Text("\(page + 1)/\(total)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.65))
                    Button(intent: NextDeliveriesPageIntent()) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(page + 1 < total ? .white : .white.opacity(0.3))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button(intent: RefreshWidgetsIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var mediumView: some View {
        let totalPages = max(1, (filteredOrders.count + 2) / 3)
        let page = min(WidgetPageStore.currentPage(), totalPages - 1)
        let slice = Array(filteredOrders.dropFirst(page * 3).prefix(3))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("Incoming Deliveries", systemImage: "shippingbox.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                if filteredOrders.count > 3 {
                    Button(intent: PrevDeliveriesPageIntent()) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(page > 0 ? .white : .white.opacity(0.3))
                    }
                    .buttonStyle(.plain)
                    Text("\(page + 1)/\(totalPages)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.7))
                    Button(intent: NextDeliveriesPageIntent()) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(page + 1 < totalPages ? .white : .white.opacity(0.3))
                    }
                    .buttonStyle(.plain)
                }
                Text("\(filteredOrders.count) active")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(WidgetTheme.accentEmerald)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(WidgetTheme.accentEmerald.opacity(0.16), in: Capsule())
                Button(intent: RefreshWidgetsIntent()) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
            }

            if filteredOrders.isEmpty {
                Spacer()
                Text("No matching active deliveries.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
            } else {
                ForEach(slice) { order in
                    HStack(spacing: 8) {
                        if entry.config.showCourierCode {
                            Text(order.carrierCode)
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(WidgetTheme.accentCyan)
                                .frame(width: 24, height: 24)
                                .background(WidgetTheme.accentCyan.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
                        }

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

// MARK: - 3. Wellness & Hydration Widget (Configurable + Interactive Log Buttons)

struct PocketDockWellnessWidget: Widget {
    let kind = "PocketDockWellnessWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: WellnessWidgetConfigIntent.self,
            provider: WellnessProvider()
        ) { entry in
            PocketDockWellnessView(entry: entry)
        }
        .configurationDisplayName("PocketDock Wellness")
        .description("Log water & stand-up breaks directly from your desktop.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct PocketDockWellnessView: View {
    @Environment(\.widgetFamily) var family
    let entry: PocketDockConfigurableEntry<WellnessWidgetConfigIntent>

    private var data: PocketDockEntry { entry.data }

    var body: some View {
        let water = data.waterItem
        let progress = water.map { Double($0.completedML) / Double(max($0.dailyGoalML, 1)) } ?? 0

        Group {
            if family == .systemSmall {
                if entry.config.focus == .routineOnly {
                    routineOnlySmall
                } else {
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
                        HStack {
                            Button(intent: LogWaterIntent()) {
                                Label("+\(max(water?.servingML ?? 250, 250)) mL", systemImage: "plus")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(WidgetTheme.accentCyan, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            if let standup = data.standupItem {
                                Button(intent: LogStandUpIntent()) {
                                    Text("\(standup.completedToday)/\(standup.dailyGoal)")
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(WidgetTheme.accentAmber)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            } else {
                HStack(spacing: 12) {
                    if entry.config.focus != .routineOnly {
                        BentoTile {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("WATER")
                                        .font(.system(size: 9, weight: .bold))
                                        .tracking(0.8)
                                        .foregroundStyle(WidgetTheme.accentCyan)
                                    Spacer()
                                    Button(intent: LogWaterIntent()) {
                                        Text("+\(max(water?.servingML ?? 250, 250))")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(WidgetTheme.accentCyan, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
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
                    }

                    if entry.config.focus != .hydrationOnly {
                        BentoTile {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("ROUTINE")
                                    .font(.system(size: 9, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(WidgetTheme.accentAmber)
                                if let standup = data.standupItem {
                                    HStack {
                                        Image(systemName: "figure.stand")
                                            .foregroundStyle(WidgetTheme.accentAmber)
                                        Text("Stand-Up")
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Button(intent: LogStandUpIntent()) {
                                            Text("+1 (\(standup.completedToday)/\(standup.dailyGoal))")
                                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                .foregroundStyle(.black)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(WidgetTheme.accentAmber, in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .font(.system(size: 11))
                                }
                                ForEach(data.medicineItems.prefix(2)) { med in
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
        }
        .containerBackground(for: .widget) {
            WidgetTheme.backgroundGradient
        }
    }

    private var routineOnlySmall: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ROUTINE")
                .font(.system(size: 9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(WidgetTheme.accentAmber)
            if let standup = data.standupItem {
                HStack {
                    Image(systemName: "figure.stand")
                        .foregroundStyle(WidgetTheme.accentAmber)
                    Text("\(standup.completedToday)/\(standup.dailyGoal)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button(intent: LogStandUpIntent()) {
                        Text("+1")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(WidgetTheme.accentAmber, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            ForEach(data.medicineItems.prefix(2)) { med in
                HStack {
                    Image(systemName: "pills.fill")
                        .foregroundStyle(WidgetTheme.accentRose)
                    Text(med.title)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Text("\(med.completedToday)/\(med.dailyGoal)")
                        .foregroundStyle(WidgetTheme.accentRose)
                }
                .font(.system(size: 11))
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 4. Cycle & Focus Widget (Configurable + Interactive Reminders)

struct PocketDockCycleFocusWidget: Widget {
    let kind = "PocketDockCycleFocusWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: CycleFocusWidgetConfigIntent.self,
            provider: CycleFocusProvider()
        ) { entry in
            PocketDockCycleFocusView(entry: entry)
        }
        .configurationDisplayName("PocketDock Cycle & Focus")
        .description("View cycle phase (with discreet mode) and check off reminders.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct PocketDockCycleFocusView: View {
    @Environment(\.widgetFamily) var family
    let entry: PocketDockConfigurableEntry<CycleFocusWidgetConfigIntent>

    private var data: PocketDockEntry { entry.data }
    private var mode: CycleFocusMode { entry.config.mode }

    var body: some View {
        Group {
            if family == .systemSmall {
                if mode == .focusOnly {
                    focusTileContent
                } else {
                    cycleTileContent
                }
            } else {
                HStack(spacing: 10) {
                    if mode != .focusOnly {
                        BentoTile { cycleTileContent }
                    }
                    if mode != .cycleOnly {
                        BentoTile { focusTileContent }
                    }
                }
            }
        }
        .containerBackground(for: .widget) {
            WidgetTheme.backgroundGradient
        }
    }

    private var cycleTileContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(mode == .discreet ? "STATUS" : "CYCLE")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(WidgetTheme.accentRose)
                Spacer()
                Image(systemName: "heart.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(WidgetTheme.accentRose)
            }
            Spacer()
            if let cycle = data.cycleSummary {
                Text("Day \(cycle.cycleDay)")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                if mode != .discreet {
                    Text(cycle.phase.rawValue.capitalized)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WidgetTheme.accentRose)
                }
                Spacer()
                Text(cycle.daysUntilNextPeriod >= 0 ? "Next in \(cycle.daysUntilNextPeriod)d" : "Active window")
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

    private var focusTileContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("FOCUS & NOTES")
                .font(.system(size: 9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(WidgetTheme.accentCyan)
            if data.openReminders.isEmpty && data.hubState.notes.isEmpty {
                Spacer()
                Text("Clear slate")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Text("No open reminders")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
            } else {
                ForEach(data.openReminders.prefix(3)) { rem in
                    Button(intent: CompleteReminderIntent(reminderId: rem.id)) {
                        HStack(spacing: 5) {
                            Image(systemName: "circle")
                                .font(.system(size: 10))
                                .foregroundStyle(WidgetTheme.accentAmber)
                            Text(rem.title)
                                .font(.system(size: 11))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if let note = data.hubState.notes.first {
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
