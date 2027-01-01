// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG
@testable import DiceRPG
@testable import PdfRPG
@testable import PhotoRPG
@testable import RuleRPG
@testable import TableRPG

/// "New Rules from Table…" as the Rule module saves it.
@Suite("Rules from a Table")
@MainActor
struct RuleTableImportTests {
    private let root: RuleRootModel

    init() {
        let diceRoot = DiceRootModel.testRoot()
        let pdfRoot = PdfRootModel.testRoot()
        let characterRoot = CharacterRootModel.testRoot(
            diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: PhotoRootModel.testRoot(),
            tableRoot: TableRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot)
        )
        root = RuleRootModel(tagController: .preview, characterRoot: characterRoot)
        let rootManager = RootManager(anyRoot: root)
        root.setUp(
            context: nil, rootManager: rootManager, adventureRootControllable: root,
            linkRegisterController: LinkRegisterController(root: rootManager)
        )
    }

    private var rules: [RuleModel] {
        root.itemController.itemDataModel.items.compactMap { root.itemController.itemSync(for: $0) }
    }

    private func entry(_ name: String, zb: String) -> CharacterRuleTableImport.Entry {
        CharacterRuleTableImport.Entry(
            name: name, tableLink: Self.rowLink,
            values: [.init(name: "Class", value: "Heiler"), .init(name: "ZB", value: zb)],
            requirements: [RuleStepRequirement(name: "Class", value: "Heiler", level: 10)]
        )
    }

    private static let rowLink = LinkBuilder.markdown(name: "Heilung", module: .table, itemId: UUID())

    @Test("Each row is a Rule in the Table's folder, and a list Rule beside it links them")
    func imports() throws {
        let provider = RuleCharacterRuleProvider(root: root)

        provider.importTable(CharacterRuleTableImport(name: "Zauber", entries: [entry("Heilung", zb: "+1"), entry("Blitz", zb: "+3")]))

        let folder = try #require(rules.first { $0.isFolder && $0.name == "Zauber" })
        let made = rules.filter { $0.parentId == folder.id }
        #expect(Set(made.map(\.name)) == ["Heilung", "Blitz"])
        let healing = try #require(made.first { $0.name == "Heilung" })
        #expect(healing.description.isEmpty)
        #expect(healing.entries.map(\.name) == ["Zauber", "Class", "ZB"])
        #expect(healing.entries.map(\.content) == [Self.rowLink, "Heiler", "+1"])
        #expect(healing.entries.allSatisfy { $0.kind == .value })
        #expect(healing.entries.map { $0.step?.kind } == [.set, .set, .set])
        #expect(healing.entries.map { $0.step?.name } == ["Zauber", "Class", "ZB"])
        #expect(healing.entries.map { $0.step?.expression } == [Self.rowLink, "Heiler", "+1"])

        let list = try #require(rules.first { !$0.isFolder && $0.name == "Zauber" })
        #expect(list.parentId == nil)
        #expect(list.entries.map(\.name) == ["Heilung", "Blitz"])
        #expect(list.entries.first?.step?.kind == .listEntry)
        #expect(list.entries.first?.step?.requirements.map(\.value) == ["Heiler"])
        let link = LinkBuilder.markdown(name: "Heilung", module: .rule, itemId: healing.id)
        #expect(list.entries.first?.content == "\(link)\nClass: Heiler\nZB: +1")
    }

    @Test("A second run keeps the folder, the list and its Rules")
    func importsAgain() throws {
        let provider = RuleCharacterRuleProvider(root: root)
        provider.importTable(CharacterRuleTableImport(name: "Zauber", entries: [entry("Heilung", zb: "+1")]))
        let list = try #require(rules.first { !$0.isFolder && $0.name == "Zauber" })

        provider.importTable(CharacterRuleTableImport(name: "Zauber", listId: list.id, entries: [entry("Blitz", zb: "+3")]))

        #expect(rules.count { $0.name == "Zauber" } == 2)
        #expect(rules.count { $0.name == "Heilung" } == 1)
        let saved = try #require(rules.first { $0.id == list.id })
        #expect(saved.entries.map(\.name) == ["Heilung", "Blitz"])
    }
}

#endif
