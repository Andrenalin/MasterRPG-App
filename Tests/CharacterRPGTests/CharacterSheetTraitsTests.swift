// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

/// Level and body height read once from the sheet of a Character that has none of its own.
@MainActor
@Suite("Level and body height from the sheet")
struct CharacterSheetTraitsTests {

    private func entry(_ name: String, _ value: String, type: ValueEntryModel.ValueType = .text) -> ValueEntryModel {
        ValueEntryModel(id: UUID(), name: name, type: type, value: value)
    }

    private func traits(_ entries: [ValueEntryModel], groups: [ValueModel] = []) -> CharacterSheetTraits {
        CharacterSheetTraits(of: ValueModel(id: UUID(), name: "Elf", entries: entries)) { id in groups.first { $0.id == id } }
    }

    @Test("Level and height are read from entries of their names")
    func reads() {
        let read = traits([entry("Stufe", "4|2", type: .number), entry("Größe", "1,80 m")])
        #expect(read == CharacterSheetTraits(level: 4, bodyHeight: "180"))
    }

    @Test("A challenge rating stands for a missing level, a fraction for level 1", arguments: [
        ("CR", "9 (5000 XP)", 9), ("HG", "1/4", 1), ("CR", "0.5", 1), ("Level", "0", 1)
    ])
    func ratings(name: String, value: String, level: Int) {
        #expect(traits([entry(name, value)]).level == level)
    }

    @Test("Nothing is read from a number that is no level, or an entry of another name")
    func ignores() {
        #expect(traits([entry("Level", "100"), entry("Spell Level Bonus", "3"), entry("Height", "tall")])
            == CharacterSheetTraits())
    }

    @Test("A measure wins over a size word, a size word gives its range")
    func sizes() {
        #expect(traits([entry("Size", "Large"), entry("Height", "250 cm")]).bodyHeight == "250")
        #expect(traits([entry("Größenkategorie", "Riesig")]).bodyHeight == "400-800")
    }

    @Test("Entries in the groups of the sheet count, also a level that is a group")
    func groups() {
        let owner = UUID()
        let level = ValueModel(id: UUID(), name: "level", entries: [entry("value", "6")], groupId: owner)
        let details = ValueModel(
            id: UUID(), name: "details",
            entries: [ValueEntryModel(id: UUID(), name: "level", type: .text, value: "", valueId: level.id), entry("Height", "6'")],
            groupId: owner
        )
        let group = ValueEntryModel(id: UUID(), name: "details", type: .text, value: "", valueId: details.id)

        #expect(traits([group], groups: [details, level]) == CharacterSheetTraits(level: 6, bodyHeight: "183"))
    }

    @Test("The sheet is read only where nobody has given a value")
    func readsOnlyUnset() {
        let entries = [entry("Level", "5"), entry("Height", "190")]
        let new = ValueModel(id: UUID(), name: "New", entries: entries)
        new.readSheetTraits { _ in nil }
        #expect(new.level == 1)

        let old = ValueModel(id: UUID(), name: "Old", entries: entries)
        old.markSheetTraitsUnread()
        old.readSheetTraits { _ in nil }
        #expect(old.level == 5)
        #expect(old.bodyHeight == "190")

        // Read once: a later entry changes nothing.
        old.entries = [entry("Level", "9")]
        old.readSheetTraits { _ in nil }
        #expect(old.level == 5)
    }

    @Test("An edit wins a merge over what was read from a sheet")
    func editWins() {
        let id = UUID()
        let read = ValueModel(id: id, name: "Elf", entries: [entry("Level", "5")])
        read.markSheetTraitsUnread()
        read.readSheetTraits { _ in nil }
        let edited = ValueModel(id: id, name: "Elf", level: 2)

        #expect(read.merge(edited).level == 2)
        #expect(edited.merge(read).level == 2)
    }

    @Test("A stored Character without level and height reads them once from its sheet and its groups")
    func readsStored() async throws {
        let root = try await MockRoot.importTestData()
        try await MockRoot.resetTestData(for: root)
        let store = try PersistentTestStore(bundles: [CoreRPG.Resources.bundle, CharacterRPG.Resources.bundle])
        let dataController = DataController(context: store.context, token: NetworkModules.value.token)
        root.itemController.itemDataModel.dataController = dataController
        let id = UUID()
        let group = ValueModel(id: UUID(), name: "Body", entries: [entry("Height", "5'10\"")], groupId: id)
        let model = ValueModel(id: id, name: "Elf", entries: [
            entry("Level", "3", type: .number),
            ValueEntryModel(id: UUID(), name: "Body", type: .text, value: "", valueId: group.id)
        ])
        model.markSheetTraitsUnread()
        root.itemController.replace(model: group, isInsert: true)
        root.itemController.replace(model: model, isInsert: true)
        try await dataController.flushPendingOperations()
        #expect(try await dataController.idsWithoutTraits().contains(id))

        await root.readSheetTraits()

        let read = try #require(root.itemController.itemSync(for: id))
        #expect(read.level == 3)
        #expect(read.bodyHeight == "178")
        #expect(try await dataController.idsWithoutTraits().isEmpty)
    }
}
