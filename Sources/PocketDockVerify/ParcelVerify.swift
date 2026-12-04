import Foundation
import PocketDockCore

func assert(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

func makeTempStore() throws -> OrderStore {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    return try OrderStore(databaseURL: dir.appendingPathComponent("test.sqlite"))
}

@main
struct ParcelVerify {
    static func main() async throws {
        // 1. Manual lock protection
        do {
            let store = try makeTempStore()
            let initial = try store.upsertOrder(
                patch: OrderPatch(
                    itemName: "Order #KT-4821",
                    merchant: "KuroThreads",
                    orderNumber: "KT-4821",
                    status: .ordered,
                    carrier: "BlueDart"
                ),
                source: .auto
            )
            let edited = try store.upsertOrder(
                patch: OrderPatch(
                    id: initial.id,
                    itemName: "Heavyweight Boxy Tee (Olive)",
                    trackingNumber: "78492018472"
                ),
                source: .manual
            )
            assert(edited.lockedFields.contains(.itemName), "itemName should be locked")
            assert(edited.lockedFields.contains(.trackingNumber), "trackingNumber should be locked")

            let afterAuto = try store.upsertOrder(
                patch: OrderPatch(
                    itemName: "Generic Shirt",
                    orderNumber: "KT-4821",
                    status: .outForDelivery,
                    trackingNumber: "9999999999"
                ),
                source: .auto
            )
            assert(afterAuto.itemName == "Heavyweight Boxy Tee (Olive)", "locked itemName overwritten")
            assert(afterAuto.trackingNumber == "78492018472", "locked trackingNumber overwritten")
            assert(afterAuto.status == OrderStatus.outForDelivery, "unlocked status should advance")
            print("PASS: manualLockProtectsFields")
        }

        // 2. Gmail thread grouping
        do {
            let store = try makeTempStore()
            let email1 = OrderEmailRecord(
                gmailMessageId: "msg-1",
                gmailThreadId: "thread-abc",
                orderId: "",
                subject: "Order confirmed",
                sender: "orders@archivelab.shop",
                extractedStage: "Ordered"
            )
            _ = try store.upsertOrder(
                patch: OrderPatch(itemName: "Graphic Tee", merchant: "ArchiveLab", status: .ordered, email: email1),
                source: .auto
            )
            let email2 = OrderEmailRecord(
                gmailMessageId: "msg-2",
                gmailThreadId: "thread-abc",
                orderId: "",
                subject: "Shipped via Shadowfax",
                sender: "orders@archivelab.shop",
                extractedStage: "In Transit"
            )
            let updated = try store.upsertOrder(
                patch: OrderPatch(status: .inTransit, carrier: "Shadowfax", trackingNumber: "SFX92837461", email: email2),
                source: .auto
            )
            let all = try store.listOrders()
            assert(all.count == 1, "expected 1 grouped order, got \(all.count)")
            assert(updated.trackingNumber == "SFX92837461", "tracking should update")
            assert(try store.emails(forOrderId: updated.id).count == 2, "expected 2 linked emails")
            print("PASS: threadGroupingPreventsDuplicates")
        }

        // 3. Schema.org + Indian courier extraction
        do {
            let extractor = OrderExtractor(ollamaURL: nil)
            let html = """
            <html><head>
            <script type="application/ld+json">
            {
              "@type": "ParcelDelivery",
              "trackingNumber": "78492018472",
              "carrier": { "name": "BlueDart" },
              "partOfOrder": { "orderNumber": "KT-4821" },
              "itemShipped": { "name": "Heavyweight Boxy Tee" },
              "deliveryStatus": "http://schema.org/DeliveryEvent"
            }
            </script>
            </head><body>Your package is out for delivery today!</body></html>
            """
            let email = GmailEmailContent(
                messageId: "m-schema",
                threadId: "t-schema",
                subject: "Out for delivery: Heavyweight Boxy Tee",
                sender: "KuroThreads <noreply@kurothreads.shop>",
                receivedAt: Date(),
                htmlBody: html,
                plainBody: ""
            )
            let patch = await extractor.extract(from: email)
            assert(patch?.trackingNumber == "78492018472", "Schema tracking mismatch")
            assert(patch?.carrier == "BlueDart", "Schema carrier mismatch")
            assert(patch?.orderNumber == "KT-4821", "Schema orderNumber mismatch")
            assert(patch?.status == .outForDelivery, "Status inference mismatch")

            let (sfxCarrier, sfxCode) = extractor.detectCarrierAndTracking(in: "Dispatched via Shadowfax AWB SFX92837461")
            assert(sfxCarrier == "Shadowfax" && sfxCode == "SFX92837461", "Shadowfax regex mismatch")

            let (amzCarrier, amzCode) = extractor.detectCarrierAndTracking(in: "Amazon.in package TBA309182736451 shipped")
            assert(amzCarrier == "Amazon Logistics" && amzCode == "TBA309182736451", "Amazon regex mismatch")

            let (dlCarrier, dlCode) = extractor.detectCarrierAndTracking(in: "Shipped via Delhivery tracking number 5112991001329642")
            assert(dlCarrier == "Delhivery" && dlCode == "5112991001329642", "Delhivery 16-digit AWB mismatch")

            let minEmail = GmailEmailContent(
                messageId: "m-min",
                threadId: "t-min",
                subject: "Your Minimalist order #504111821 is on the way",
                sender: "Minimalist <help@beminimalist.co>",
                receivedAt: Date(),
                htmlBody: "<p>Expected delivery date is 05 Dec 2026. Shadowfax tracking number: SF4622933689MML</p>",
                plainBody: ""
            )
            let minPatch = await extractor.extract(from: minEmail)
            assert(minPatch?.etaText == "2026-12-05", "Minimalist canonical ETA mismatch: \(minPatch?.etaText ?? "nil")")

            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd"
            let dec4 = df.date(from: "2026-12-04")!
            let dec5 = df.date(from: "2026-12-05")!
            let rec = OrderRecord(itemName: "Serum", merchant: "Minimalist", status: .inTransit, etaText: "2026-12-05", updatedAt: dec4)
            assert(rec.displayETA(relativeTo: dec4) == "Tomorrow", "Expected Tomorrow on Dec 4")
            assert(rec.displayETA(relativeTo: dec5) == "Today", "Expected Today on Dec 5")

            // Legacy "Tomorrow" saved on Dec 4 must also roll over to "Today" on Dec 5
            let legacy = OrderRecord(itemName: "Serum", merchant: "Minimalist", status: .inTransit, etaText: "Tomorrow", updatedAt: dec4)
            assert(legacy.displayETA(relativeTo: dec5) == "Today", "Legacy Tomorrow must become Today on Dec 5")
            print("PASS: extractorParsesSchemaAndCouriers")
        }

        // 4. Carrier tracking URLs & Ship24 JSON
        do {
            let tracker = CarrierTrackerService()
            let bdOrder = OrderRecord(itemName: "Tee", merchant: "Shop", carrier: "BlueDart", trackingNumber: "78492018472")
            assert(tracker.trackingURL(for: bdOrder)?.absoluteString.contains("bluedart.com") == true, "BlueDart URL mismatch")

            let ship24JSON = """
            {
              "data": {
                "trackings": [{
                  "shipment": { "statusMilestone": "out_for_delivery" },
                  "events": [{ "courierCode": "bluedart", "status": "Out for delivery" }]
                }]
              }
            }
            """.data(using: .utf8)!
            let patch = tracker.parseShip24Response(data: ship24JSON, orderId: bdOrder.id)
            assert(patch?.status == .outForDelivery, "Ship24 milestone mismatch")
            assert(patch?.carrier == "Bluedart", "Ship24 carrier mismatch")
            print("PASS: carrierTrackingAndShip24")
        }

        // 5. Two orders from same merchant with different tracking numbers must never cross-merge
        do {
            let store = try makeTempStore()
            let extractor = OrderExtractor(ollamaURL: nil)

            // Ensure "Order confirmation" does NOT extract "confirmation" as orderNumber
            assert(extractor.detectOrderNumber(in: "Order confirmation from Angry Toast") == nil, "Word-only orderNumber must not match")

            let e1 = OrderEmailRecord(gmailMessageId: "m-a", gmailThreadId: "t-angry", orderId: "", subject: "Order #AT-101 cancelled", sender: "orders@angrytoast.in", extractedStage: "Cancelled")
            let e2 = OrderEmailRecord(gmailMessageId: "m-b", gmailThreadId: "t-angry", orderId: "", subject: "Order #AT-102 shipped", sender: "orders@angrytoast.in", extractedStage: "In Transit")

            let a = try store.upsertOrder(patch: OrderPatch(itemName: "Toast Tee A", merchant: "Angry Toast", orderNumber: "AT-101", status: .cancelled, trackingNumber: "TRK-C", email: e1), source: .auto)
            let b = try store.upsertOrder(patch: OrderPatch(itemName: "Toast Tee B", merchant: "Angry Toast", orderNumber: "AT-102", status: .inTransit, trackingNumber: "TRK-D", email: e2), source: .auto)

            assert(a.id != b.id, "Two distinct orders must stay separate")
            assert(a.trackingNumber == "TRK-C" && a.status == .cancelled, "Order A tracking/status mismatch")
            assert(b.trackingNumber == "TRK-D" && b.status == .inTransit, "Order B tracking/status mismatch")
            print("PASS: distinctOrdersSameMerchantStaySeparate")
        }

        // 6. PockerHubStore module toggles, ordering, wellness, and birthdays
        do {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let hub = PockerHubStore(fileURL: dir.appendingPathComponent("hub.json"))
            var prefs = hub.setModuleEnabled(.birthdays, enabled: false)
            assert(prefs.first(where: { $0.module == .birthdays })?.isEnabled == false, "Birthday module should be disabled")
            prefs = hub.moveModule(at: 1, direction: -1)
            assert(prefs[0].module == .meetings, "Meetings should move to index 0")

            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd"
            let dec5 = df.date(from: "2026-12-05")!
            let bday = BirthdayEntry(name: "Aarav", month: 12, day: 6)
            assert(bday.displayCountdown(from: dec5) == "Tomorrow", "Birthday countdown mismatch")

            // Wellness slot generation: Medicine exact times, Water active hours, Stand-Up breaks
            let med = WellnessItem(kind: .medicine, title: "Vitamin D", scheduledTimes: ["09:00", "21:00"])
            assert(med.dailyNotificationSlots().count == 2, "Medicine should have 2 exact daily slots")
            let water = WellnessItem(kind: .water, title: "Water", intervalMinutes: 60, servingML: 250, dailyGoalML: 2500, activeStartHour: 9, activeEndHour: 12)
            assert(water.dailyNotificationSlots().count == 4, "Water 9-12 hourly should have 4 slots")
            let stand = WellnessItem(kind: .standUp, title: "Stand Up", intervalMinutes: 45, activeStartHour: 9, activeEndHour: 12)
            assert(stand.dailyNotificationSlots().count == 5, "Stand-up 9-12 every 45m should have 5 slots")

            // Overnight schedule: 11 AM (11) to 3 AM (3) hourly -> 17 slots (11..23, 0..3)
            let nightOwl = WellnessItem(kind: .water, title: "Night Water", intervalMinutes: 60, activeStartHour: 11, activeEndHour: 3)
            let nightSlots = nightOwl.dailyNotificationSlots()
            assert(nightSlots.count == 17, "11 AM to 3 AM hourly should yield 17 slots, got \(nightSlots.count)")
            assert(nightSlots.first?.hour == 11 && nightSlots.last?.hour == 3, "Overnight start/end hour mismatch")

            // Empty weekdays produces 0 slots
            let pausedDays = WellnessItem(kind: .standUp, title: "Stand", intervalMinutes: 60, activeStartHour: 9, activeEndHour: 17, activeWeekdays: [])
            assert(pausedDays.dailyNotificationSlots().isEmpty, "Empty weekdays must produce 0 slots")
            print("PASS: pockerHubModulesAndOrdering")
        }

        // 7. CycleTracker clinical math (rolling avg, backward luteal ovulation, variability, late phase)
        do {
            let logs = [
                CycleLog(startDate: "2026-10-01", periodLengthDays: 5),
                CycleLog(startDate: "2026-10-31", periodLengthDays: 5) // 30-day cycle
            ]
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd"
            let nov16 = df.date(from: "2026-11-16")! // Day 17 of 30d cycle -> ovulation Nov 16 (30 - 14 = 16)
            let summary = CycleAnalyzer.analyze(logs: logs, config: CycleConfig(), relativeTo: nov16)!
            assert(summary.averageCycleLength == 30, "Expected 30-day rolling average")
            assert(summary.phase == .fertile, "Expected fertile window on Nov 16, got \(summary.phase)")

            let dec05 = df.date(from: "2026-12-05")! // Day 36 -> takingTime
            let lateSummary = CycleAnalyzer.analyze(logs: logs, config: CycleConfig(), relativeTo: dec05)!
            assert(lateSummary.phase == .takingTime, "Expected variable/late phase on day 36")
            print("PASS: cycleTrackerClinicalMath")
        }

        print("ALL 7 VERIFICATION SUITES PASSED")
    }
}
