import Foundation
import XCTest
@testable import ParcelCore

final class ParcelCoreTests: XCTestCase {

    private func makeTempStore() throws -> OrderStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return try OrderStore(databaseURL: dir.appendingPathComponent("test.sqlite"))
    }

    func testManualLockProtectsFields() throws {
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
        XCTAssertTrue(edited.lockedFields.contains(.itemName))
        XCTAssertTrue(edited.lockedFields.contains(.trackingNumber))

        let afterAuto = try store.upsertOrder(
            patch: OrderPatch(
                orderNumber: "KT-4821",
                itemName: "Generic Shirt",
                status: .outForDelivery,
                trackingNumber: "9999999999"
            ),
            source: .auto
        )

        XCTAssertEqual(afterAuto.itemName, "Heavyweight Boxy Tee (Olive)")
        XCTAssertEqual(afterAuto.trackingNumber, "78492018472")
        XCTAssertEqual(afterAuto.status, .outForDelivery)
    }

    func testThreadGroupingPreventsDuplicates() throws {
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
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(updated.trackingNumber, "SFX92837461")
        let emails = try store.emails(forOrderId: updated.id)
        XCTAssertEqual(emails.count, 2)
    }

    func testExtractorParsesSchemaAndCouriers() async {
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
        XCTAssertEqual(patch?.trackingNumber, "78492018472")
        XCTAssertEqual(patch?.carrier, "BlueDart")
        XCTAssertEqual(patch?.orderNumber, "KT-4821")
        XCTAssertEqual(patch?.status, .outForDelivery)

        let (sfxCarrier, sfxCode) = extractor.detectCarrierAndTracking(in: "Dispatched via Shadowfax AWB SFX92837461")
        XCTAssertEqual(sfxCarrier, "Shadowfax")
        XCTAssertEqual(sfxCode, "SFX92837461")

        let (amzCarrier, amzCode) = extractor.detectCarrierAndTracking(in: "Amazon.in package TBA309182736451 shipped")
        XCTAssertEqual(amzCarrier, "Amazon Logistics")
        XCTAssertEqual(amzCode, "TBA309182736451")
    }

    func testCarrierTrackingAndShip24() {
        let tracker = CarrierTrackerService()
        let bdOrder = OrderRecord(itemName: "Tee", merchant: "Shop", carrier: "BlueDart", trackingNumber: "78492018472")
        XCTAssertTrue(tracker.trackingURL(for: bdOrder)?.absoluteString.contains("bluedart.com") == true)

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
        XCTAssertEqual(patch?.status, .outForDelivery)
        XCTAssertEqual(patch?.carrier, "Bluedart")
    }
}
