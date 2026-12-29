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

/// "Level Up" with a list Rule, through the Rule module: the list is found by the step's link, and the Character is saved.
@Suite("Level up from a list Rule")
@MainActor
struct RuleListLevelUpTests {
    @Test("A talent of the list is written into the Character, and the level-up Rule's export carries the list")
    func levelUp() async throws {
        // Given
        let diceRoot = DiceRootModel.testRoot()
        let pdfRoot = PdfRootModel.testRoot()
        let characterRoot = CharacterRootModel.testRoot(
            diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: PhotoRootModel.testRoot(),
            tableRoot: TableRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot)
        )
        let root = RuleRootModel(tagController: .preview, characterRoot: characterRoot)
        let rootManager = RootManager(anyRoot: root)
        root.setUp(
            context: nil, rootManager: rootManager, adventureRootControllable: root,
            linkRegisterController: LinkRegisterController(root: rootManager)
        )

        let listId = UUID()
        let akrobatId = UUID()
        root.itemController.replace(
            model: RuleModel.fixture(id: listId, name: "Talente", entries: [
                .fixture(
                    id: akrobatId, name: "Akrobat", content: "Springt weit.",
                    step: RuleStep(kind: .listEntry, requirements: [
                        RuleStepRequirement(name: "Klasse", value: "Krieger", level: 4, rank: 3)
                    ])
                )
            ]),
            isInsert: true
        )
        let levelUpId = UUID()
        let choiceId = UUID()
        let listLink = CharacterRuleTableChoice(id: listId, name: "Talente", module: .rule).link
        let levelUp = RuleModel.fixture(id: levelUpId, name: "Level up", entries: [
            .fixture(
                id: choiceId, name: "Talent", content: "", kind: .group,
                step: RuleStep(kind: .choice, name: "Talente", tables: [RuleStepTable(link: listLink)])
            ),
            .fixture(name: "Rank", content: "", parentId: choiceId, step: RuleStep(kind: .add, options: ["{entry}"], amount: 1)),
            .fixture(name: "Write", content: "", parentId: choiceId, step: RuleStep(kind: .write, name: "Talent"))
        ])
        levelUp.tags = ["level-up"]
        root.itemController.replace(model: levelUp, isInsert: true)

        let characterId = UUID()
        let character = ValueModel(id: characterId, name: "Mira", entries: [
            ValueEntryModel(id: UUID(), name: "Klasse", type: .text, value: "Krieger")
        ])
        character.level = 3
        characterRoot.itemController.replace(model: character, isInsert: true)

        #expect(characterRoot.listChoices().map(\.id) == [listId])
        let steps = try #require(characterRoot.levelUpSteps)
        let model = CharacterLevelUpModel(steps: steps)

        // When
        model.begin(characterId: characterId)
        #expect(model.changes.map(\.name) == ["Akrobat"])
        model.apply()

        // Then
        let saved = try #require(characterRoot.itemController.itemSync(for: characterId))
        let link = LinkBuilder.markdown(name: "Akrobat", module: .rule, itemId: listId, entryId: akrobatId)
        #expect(saved.level == 4)
        #expect(saved.entries.map(\.name) == ["Klasse", link])
        #expect(saved.entries.last?.value == "1")

        let exported = root.exportController.exporting(itemIds: ItemModuleIds(ids: [levelUpId], module: .rule))
        #expect(Set(exported.ids[.rule, default: []]) == [levelUpId, listId])
    }
}
#endif
