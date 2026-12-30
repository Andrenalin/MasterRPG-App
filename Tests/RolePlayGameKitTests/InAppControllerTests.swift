// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import StoreKit
import StoreKitTest
import Testing

@testable import RolePlayGameKit

@MainActor
private final class SupporterEntitlementFixture {
    var productIds: Set<Product.ID> = []
    var fetchCount = 0
    var syncCount = 0

    func fetchProductIds() async -> Set<Product.ID> {
        fetchCount += 1
        await Task.yield()
        return productIds
    }

    func synchronize() async throws {
        syncCount += 1
        await Task.yield()
    }
}

private struct StoreKitConfiguration: Decodable {
    struct ProductConfiguration: Decodable {
        let productID: String
        let type: String
    }

    let products: [ProductConfiguration]
}

@Suite("Supporter purchases", .serialized)
@MainActor
struct InAppControllerTests {
    @Test("Preparation is single-flight across windows")
    func preparationIsSingleFlight() async {
        let fixture = SupporterEntitlementFixture()
        fixture.productIds = [SupporterProduct.silver.rawValue]
        let model = InAppModel()
        let controller = InAppController(
            model: model,
            entitlementProductIds: fixture.fetchProductIds
        )

        async let first: Void = controller.prepare()
        async let second: Void = controller.prepare()
        async let third: Void = controller.prepare()
        _ = await (first, second, third)

        #expect(fixture.fetchCount == 1)
        #expect(model.hasPrepared)
        #expect(!model.isLoading)
        #expect(model.supporterTier == .silver)
    }

    @Test("Restore is single-flight and refreshes the entitlement")
    func restoreIsSingleFlight() async {
        let fixture = SupporterEntitlementFixture()
        fixture.productIds = [SupporterProduct.gold.rawValue]
        let model = InAppModel()
        let controller = InAppController(
            model: model,
            entitlementProductIds: fixture.fetchProductIds,
            synchronizeStore: fixture.synchronize
        )

        async let first: Void = controller.restorePurchases()
        async let second: Void = controller.restorePurchases()
        _ = await (first, second)

        #expect(fixture.syncCount == 1)
        #expect(fixture.fetchCount == 1)
        #expect(!model.isLoading)
        #expect(model.supporterTier == .gold)
    }

    @Test("Transaction observation does not retain the model")
    func transactionObservationDoesNotRetainModel() async {
        weak var weakModel: InAppModel?

        do {
            let model = InAppModel()
            weakModel = model
            InAppController(model: model).startObservingTransactionUpdates()
        }

        await Task.yield()

        #expect(weakModel == nil)
    }

    @Test("Upgrades and revocations resolve the highest active tier")
    func entitlementLifecycle() async {
        let fixture = SupporterEntitlementFixture()
        let model = InAppModel()
        let controller = InAppController(
            model: model,
            entitlementProductIds: fixture.fetchProductIds
        )

        fixture.productIds = [SupporterProduct.bronze.rawValue]
        await controller.fetchActiveTransactions()
        #expect(model.supporterTier == .bronze)

        fixture.productIds = [
            SupporterProduct.bronze.rawValue,
            SupporterProduct.gold.rawValue,
        ]
        await controller.fetchActiveTransactions()
        #expect(model.supporterTier == .gold)

        fixture.productIds = [SupporterProduct.bronze.rawValue]
        await controller.fetchActiveTransactions()
        #expect(model.supporterTier == .bronze)
    }

    @Test("StoreKit configuration contains three non-consumable supporter products")
    func storeKitConfigurationIsValid() throws {
        // A copy of the scheme's configuration that only the tests carry: the app does not ship one.
        let configurationURL = try #require(
            Bundle(for: SupporterEntitlementFixture.self).url(forResource: "MasterRPG", withExtension: "storekit")
        )

        _ = try SKTestSession(contentsOf: configurationURL)
        let data = try Data(contentsOf: configurationURL)
        let configuration = try JSONDecoder().decode(
            StoreKitConfiguration.self,
            from: data
        )

        #expect(Set(configuration.products.map(\.productID)) == Set(SupporterProduct.productIds))
        #expect(configuration.products.allSatisfy { $0.type == "NonConsumable" })
    }
}
#endif
