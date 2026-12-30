// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import CharacterRPG

/// The creatures and persons of an adventure are saved as Characters: the character run of the stat block import.
@MainActor
@Suite("Characters from stat blocks")
struct CharacterStatBlockImportTests {
    private func block(_ key: Int, _ name: String, attributes: [(String, String)], description: String = "") -> CharacterFromStatBlock {
        let entries = attributes.map { CharacterSheetEntriesTestSupport.entry($0.0, $0.1) }
        let result = CharacterImportResult(sections: [CharacterImportResult.Section(id: UUID(), title: "", entries: entries)], pendingDice: [])
        return CharacterFromStatBlock(key: key, name: name, description: description, result: result, portraitData: nil)
    }

    @Test("A stat block is a Character with an entry for each value and the text no entry took as its description")
    func saves() async throws {
        let root = try await MockRoot.importTestData()
        let wolf = block(1, "Wolf", attributes: [("KÖR", "5"), ("AGI", "7"), ("Talente", "Witterung I")], description: "Ein grauer Wolf.")

        let ids = await root.saveStatBlocks([wolf], folderName: "Der Turm").ids

        let id = try #require(ids[1])
        let character = try #require(root.itemController.itemSync(for: id))
        #expect(character.name == "Wolf")
        #expect(character.description == "Ein grauer Wolf.")
        #expect(character.entries.map(\.name) == ["KÖR", "AGI", "Talente"])
        #expect(character.entries.map(\.value) == ["5", "7", "Witterung I"])
        // One Character needs no folder.
        #expect(character.parentId == nil)
    }

    @Test("Several creatures go into one folder named like the PDF")
    func folder() async throws {
        let root = try await MockRoot.importTestData()
        let blocks = [
            block(3, "Goblin", attributes: [("KÖR", "5")]),
            block(8, "Oger", attributes: [("KÖR", "12")]),
        ]

        let ids = await root.saveStatBlocks(blocks, folderName: " Bestiarium ").ids

        let goblinId = try #require(ids[3])
        let ogreId = try #require(ids[8])
        let goblin = try #require(root.itemController.itemSync(for: goblinId))
        let ogre = try #require(root.itemController.itemSync(for: ogreId))
        let folderId = try #require(goblin.parentId)
        #expect(ogre.parentId == folderId)
        let folder = try #require(root.itemController.itemSync(for: folderId))
        #expect(folder.category == .folder)
        #expect(folder.name == "Bestiarium")
    }

    @Test("Nothing to save makes nothing")
    func nothing() async throws {
        let root = try await MockRoot.importTestData()
        let before = root.itemController.itemDataModel.items.count
        let ids = await root.saveStatBlocks([], folderName: "x").ids
        #expect(ids.isEmpty)
        #expect(root.itemController.itemDataModel.items.count == before)
    }
}

private enum CharacterSheetEntriesTestSupport {
    /// A number entry for a whole number, else a text entry.
    static func entry(_ name: String, _ value: String) -> CharacterImportResult.Entry {
        CharacterImportResult.Entry(name: name, kind: Int(value) == nil ? .text : .number, value: value, diceId: nil)
    }
}

#endif
