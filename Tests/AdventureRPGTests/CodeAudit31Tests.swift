// @copyright André Trettin

#if canImport(Testing)
@testable import CoreRPG
import Foundation
import RPGResourcesDebug
import Testing

@testable import AdventureRPG

@MainActor
@Suite("Code audit 31: imports during a game", .serialized)
struct CodeAudit31ImportTests {
    /// §5.3: a persisted manual-review import compares the backup with the library, not with the
    /// session's game copy. An item equal to the library was offered as changed, and accepting it
    /// wrote the session's state into the library.
    @Test("A manual review during a game compares with the library, not the game copy")
    func manualReviewDuringGameUsesLibrary() async throws {
        let root = try await MockRoot.importTestData()
        try await MockRoot.resetTestData(for: root)
        let url = try #require(ResourcesDebug.bundle.url(forResource: ResourcesDebug.adventureTestData, withExtension: "gmz"))
        _ = try await root.importController.importUrl(from: url).value

        let controller = root.itemController
        let itemId = try #require(controller.itemDataModel.items.first)
        let library = try #require(controller.itemSync(for: itemId, noGame: true))
        root.gameController.setGame(item: library.copy(), itemId: itemId)
        controller.itemDataModel.isGameMode = true
        defer { controller.itemDataModel.isGameMode = false }
        let gameItem = try #require(controller.itemDataModel.gameItemData[itemId] as? AdventureModel)
        gameItem.name = "Session name"

        let importModel = ItemDataImportModel()
        importModel.importMode = .manual
        _ = try await root.importController.importUrl(from: url, importModel: importModel).value

        let adventure = importModel.reviewModel?.modules.first { $0.id == .adventure }
        #expect(importModel.isReviewReady)
        #expect(adventure?.changedItems.isEmpty ?? true)
        #expect(adventure?.reviewItems.isEmpty ?? true)
    }
}

#endif
