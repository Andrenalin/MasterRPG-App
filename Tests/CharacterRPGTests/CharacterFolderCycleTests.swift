// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

/// A merge of two devices can leave folders that contain each other.
@MainActor
@Suite("Character folders in a cycle", .serialized)
struct CharacterFolderCycleTests {
    @Test("Counting and collecting folders that contain each other ends", .timeLimit(.minutes(1)))
    func cycle() async throws {
        let root = try await MockRoot.importTestData()
        let firstId = UUID(), secondId = UUID()
        let first = ValueModel(id: firstId, name: "First", category: .folder, parentId: secondId)
        let second = ValueModel(id: secondId, name: "Second", category: .folder, parentId: firstId)
        let member = ValueModel(id: UUID(), name: "Wolf", category: .monster, parentId: firstId)
        for model in [first, second, member] {
            root.itemController.replace(model: model, isInsert: true, forceSave: true)
        }

        let folders = root.folderChoices()
        let candidates = root.creatureCandidates(inFolders: [firstId])

        #expect(folders.first { $0.id == firstId }?.count == 1)
        #expect(folders.first { $0.id == secondId }?.count == 1)
        #expect(candidates.map(\.name) == ["Wolf"])
    }
}
#endif
