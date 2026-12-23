// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import GameRPG

/// "Restart" at the end of a Solo Game.
@MainActor
@Suite("Solo Game restart")
struct SoloRestartTests {
    @Test("A second tap while the game restarts does nothing")
    func secondTap() async throws {
        let root = try await MockRoot.createGameRoot()
        let adventureId = UUID(), endId = UUID()
        let link = LinkBuilder.markdown(name: "Go", module: .adventure, itemId: adventureId, entryId: endId)
        let tree = try #require(CoMasterTree(title: "T", entries: [
            AdventureEntryModel(id: UUID(), name: "Start", content: "→ \(link)"),
            AdventureEntryModel(id: endId, name: "End", content: "Done.")
        ]))
        let coMaster = CoMasterGameModel(tree: tree, adventureId: adventureId)
        coMaster.isWorking = true
        root.gameModel.coMaster = coMaster

        let restarted = await root.restartCoMaster()

        #expect(!restarted)
        #expect(root.gameModel.coMaster === coMaster)
    }
}
#endif
