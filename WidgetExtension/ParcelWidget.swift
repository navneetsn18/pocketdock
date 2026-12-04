import ParcelCore
import SwiftUI
import WidgetKit

struct ParcelEntry: TimelineEntry {
    let date: Date
    let orders: [OrderRecord]
}

struct ParcelTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ParcelEntry {
        ParcelEntry(date: Date(), orders: [
            OrderRecord(itemName: "Heavyweight Boxy Tee", merchant: "KuroThreads", status: .outForDelivery, carrier: "BlueDart", etaText: "6:00 PM")
        ])
    }

    func getSnapshot(in context: Context, completion: @escaping (ParcelEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ParcelEntry>) -> Void) {
        let entry = loadEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func loadEntry() -> ParcelEntry {
        let store = try? OrderStore(databaseURL: OrderStore.defaultDatabaseURL())
        let active = (try? store?.listOrders().filter { $0.status != .delivered }) ?? []
        return ParcelEntry(date: Date(), orders: active)
    }
}

struct ParcelWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: ParcelEntry

    var body: some View {
        switch family {
        case .systemSmall:
            smallView
        default:
            mediumView
        }
    }

    private var smallView: some View {
        let top = entry.orders.first
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(top?.status == .outForDelivery ? "OUT TODAY" : "INCOMING")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.green)
                Spacer()
                Text(top?.carrierCode ?? "PK")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.blue)
            }
            Spacer()
            Text(top?.itemName ?? "No Active Orders")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
            Text(top?.merchant ?? "Gmail synced")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            HStack {
                Text(top?.etaText ?? "—")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                Spacer()
                if entry.orders.count > 1 {
                    Text("+\(entry.orders.count - 1)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .containerBackground(.ultraThinMaterial, for: .widget)
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Incoming Deliveries")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(entry.orders.count) active")
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
            }
            ForEach(entry.orders.prefix(2)) { order in
                HStack(spacing: 8) {
                    Text(order.carrierCode)
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.blue)
                        .frame(width: 22, height: 22)
                        .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(order.itemName)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Text("\(order.carrier) · \(order.status.displayTitle)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(order.etaText.isEmpty ? order.status.shortTitle : order.etaText)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(order.status == .outForDelivery ? .green : .secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .containerBackground(.ultraThinMaterial, for: .widget)
    }
}

@main
struct ParcelWidget: Widget {
    let kind: String = "ParcelWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ParcelTimelineProvider()) { entry in
            ParcelWidgetView(entry: entry)
        }
        .configurationDisplayName("Parcel Deliveries")
        .description("Track upcoming deliveries right on your macOS desktop.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
