// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

@MainActor
@Suite("Code audit 31: Character from a photo")
struct CodeAudit31GenerateTests {
    /// §5.34: a Character generated from a photo during a game must reach the library.
    @Test("A Character generated from a photo during a game is saved to the library")
    func generatedCharacterReachesLibrary() async throws {
        let root = CharacterRootModel.previewFixture(models: [])
        root.itemController.itemDataModel.isGameMode = true
        defer { root.itemController.itemDataModel.isGameMode = false }

        let itemId = try #require(await root.editController.generateQuickCharacter(name: "Portrait", photoId: UUID()))

        #expect(root.itemController.itemSync(for: itemId, noGame: true) != nil)
    }
}
#endif
