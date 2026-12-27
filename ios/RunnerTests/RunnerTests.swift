import XCTest
import StoreKit
import StoreKitTest

final class RunnerTests: XCTestCase {
    func testPackagedIdentity() throws {
        let host = Bundle.main
        XCTAssertEqual(host.bundleIdentifier, "love.graceconnect")
        let plugins = try XCTUnwrap(host.builtInPlugInsURL)
        let widget = try XCTUnwrap(Bundle(url: plugins.appendingPathComponent("GraceWidgets.appex")))
        XCTAssertEqual(widget.bundleIdentifier, "love.graceconnect.GraceWidgets")
        for field in ["CFBundleVersion", "CFBundleShortVersionString"] {
            XCTAssertEqual(host.object(forInfoDictionaryKey: field) as? String,
                           widget.object(forInfoDictionaryKey: field) as? String)
        }
        XCTAssertNotNil(widget.url(forResource: "daily_grace", withExtension: "json"))
        for target in [host, widget] {
            XCTAssertNotNil(target.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        }
        for sound in ["default", "daily", "message", "prayer", "live", "quiz"] {
            XCTAssertNotNil(host.url(forResource: "grace_" + sound, withExtension: "wav"))
        }
    }

    // No purchase, sync, transaction mutation or network billing endpoint.
    func testLocalSubscriptionMetadata() async throws {
        let file = try XCTUnwrap(Bundle(for: RunnerTests.self).url(forResource: "GraceConnect", withExtension: "storekit"))
        struct Fixture: Decodable {
            struct Group: Decodable {
                struct Plan: Decodable { let productID, displayPrice: String }
                let subscriptions: [Plan]
            }
            let subscriptionGroups: [Group]
        }
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: file))
        let prices = Dictionary(uniqueKeysWithValues: fixture.subscriptionGroups.flatMap(\.subscriptions).map {
            ($0.productID, Decimal(string: $0.displayPrice, locale: Locale(identifier: "en_US_POSIX")))
        })
        XCTAssertEqual(prices.count, 25)
        let session = try SKTestSession(contentsOf: file)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.storefront = "USA"
        defer { withExtendedLifetime(session) {} }
        let tiers = ["0_50", "51_100", "101_150", "151_200", "201_300",
                     "301_400", "401_500", "501_700", "701_900", "901_1000"]
        let ids = tiers.enumerated().flatMap { index, tier in
            (index < 5 ? ["monthly", "quarterly", "annual"] : ["monthly", "quarterly"])
                .map { "love.graceconnect.tier_" + tier + "." + $0 }
        }
        // A clean simulator can take several seconds to start StoreKit services.
        var items = [Product]()
        for attempt in 0..<5 {
            items = try await Product.products(for: ids)
            if items.count == ids.count { break }
            if attempt < 4 { try await Task.sleep(nanoseconds: 3_000_000_000) }
        }
        XCTAssertEqual(Set(items.map(\.id)), Set(ids))
        for item in items {
            let sub = try XCTUnwrap(item.subscription)
            XCTAssertFalse(item.displayPrice.isEmpty)
            XCTAssertEqual(item.price, try XCTUnwrap(prices[item.id] ?? nil))
            XCTAssertEqual(sub.subscriptionPeriod.unit, item.id.hasSuffix(".annual") ? .year : .month)
            XCTAssertEqual(sub.subscriptionPeriod.value, item.id.hasSuffix(".quarterly") ? 3 : 1)
            let offer = try XCTUnwrap(sub.introductoryOffer)
            XCTAssertEqual(offer.paymentMode, .freeTrial)
            XCTAssertEqual(offer.period.unit, .month)
            XCTAssertEqual(offer.period.value, 1)
            XCTAssertEqual(offer.periodCount, 1)
        }
    }
}
