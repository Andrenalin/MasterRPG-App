// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import RuleRPG
import Testing

@testable import RolePlayGameKit

@MainActor
@Suite("Foundry VTT values merged into the Rules of a book")
struct FoundryRuleMergeTests {

    private let spellFolder = UUID()

    private func spellList(content: String) -> RuleModel {
        RuleModel(id: UUID(), name: "Zauber", entries: [
            RuleEntryModel(id: UUID(), name: "Feuerball", content: content, step: RuleStep(kind: .listEntry))
        ])
    }

    private var spellRow: RuleModel {
        RuleModel(id: UUID(), name: "Feuerball", entries: [
            RuleEntryModel(id: UUID(), name: "ZB", content: "+1", kind: .value, step: RuleStep(kind: .set, name: "ZB"))
        ], parentId: spellFolder)
    }

    /// The values of a Foundry spell, nested as the Rule made from it holds them.
    private var fireball: [RuleEntryModel] {
        let modifier = RuleEntryModel(id: UUID(), name: "spellModifier", content: "", kind: .group)
        let distance = RuleEntryModel(id: UUID(), name: "maxDistance", content: "", kind: .group)
        return [
            modifier,
            RuleEntryModel(id: UUID(), name: "numerical", content: "2", kind: .value, parentId: modifier.id),
            distance,
            RuleEntryModel(id: UUID(), name: "value", content: "50", kind: .value, parentId: distance.id),
            RuleEntryModel(id: UUID(), name: "unit", content: "meter", kind: .value, parentId: distance.id),
            RuleEntryModel(id: UUID(), name: "price", content: "650", kind: .value)
        ]
    }

    @Test("A list entry gets the values its text lacks, and keeps what the scan wrote")
    func fillsListEntry() throws {
        let list = spellList(content: "ZB: +1\nPreis: 700GM")
        var merge = FoundryRuleMerge(rules: [list])

        let targets = merge.merge(name: "feuerball", subtype: "spell", description: "", entries: fireball)

        #expect(targets == [FoundryRuleMerge.Target(ruleId: list.id, entryId: list.entries[0].id)])
        let merged = try #require(merge.changed.first)
        #expect(merged.entries[0].content == "ZB: +1\nPreis: 700GM\nDistanz: 50m")
        // The library's own Rule is only written with the import.
        #expect(list.entries[0].content == "ZB: +1\nPreis: 700GM")
    }

    @Test("A bare 0 bonus is the placeholder of a scan and is replaced")
    func replacesPlaceholder() throws {
        var merge = FoundryRuleMerge(rules: [spellList(content: "ZB: 0")])

        _ = merge.merge(name: "Feuerball", subtype: "spell", description: "", entries: fireball)

        #expect(try #require(merge.changed.first).entries[0].content == "ZB: +2\nDistanz: 50m\nPreis: 650GM")
    }

    @Test("The Rule of a row comes first and gets the values it lacks")
    func fillsRow() throws {
        let row = spellRow
        let list = spellList(content: "ZB: +1")
        var merge = FoundryRuleMerge(rules: [list, row], folderNames: [spellFolder: "Zauber"])

        let targets = merge.merge(name: "Feuerball", subtype: "spell", description: "Ein Ball.", entries: fireball)

        #expect(targets.map(\.ruleId) == [row.id, list.id])
        let merged = try #require(merge.changed.first { $0.id == row.id })
        #expect(merged.entries.map(\.name) == ["ZB", "Distanz", "Preis"])
        #expect(merged.entries.first?.content == "+1")
        #expect(merged.description == "Ein Ball.")
    }

    @Test("Another name or kind is no match")
    func noMatch() {
        var merge = FoundryRuleMerge(rules: [spellList(content: "ZB: 0")])

        #expect(merge.merge(name: "Eisball", subtype: "spell", description: "", entries: fireball).isEmpty)
        #expect(merge.merge(name: "Feuerball", subtype: "weapon", description: "", entries: fireball).isEmpty)
        #expect(merge.changed.isEmpty)
    }
}

#endif
