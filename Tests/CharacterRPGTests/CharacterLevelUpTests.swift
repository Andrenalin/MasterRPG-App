// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

/// The level and body height of a Character, and "Level Up" with a level-up Rule.
@MainActor
@Suite("Character level and level-up")
struct CharacterLevelUpTests {

    // MARK: - Level and body height

    @Test("A new Character is level 1 and of normal size, and keeps both through the package format")
    func defaultsAndCoding() throws {
        let plain = ValueModel(id: UUID(), name: "Elf")
        #expect(plain.level == 1)
        #expect(plain.bodyHeight == "140-210")

        let set = ValueModel(id: UUID(), name: "Ogre", level: 7, bodyHeight: "210-260")
        let decoded = try JSONDecoder().decode(ValueModel.self, from: JSONEncoder().encode(set))
        #expect(decoded.level == 7)
        #expect(decoded.bodyHeight == "210-260")
    }

    @Test("A set level wins a merge over a Character that never had one, also when it was loaded later")
    func setLevelWinsOverDefault() {
        let id = UUID()
        let set = ValueModel(id: id, name: "Elf", level: 4)
        let loadedLater = ValueModel(id: id, name: "Elf")

        #expect(set.merge(loadedLater).level == 4)
        #expect(loadedLater.merge(set).level == 4)
    }

    @Test("Level and body height change the version only when they are set")
    func versionDigest() {
        let id = UUID()
        let plain = ValueModel(id: id, name: "Elf")

        #expect(ValueModel(id: id, name: "Elf", level: 1, bodyHeight: "140-210").version == plain.version)
        #expect(ValueModel(id: id, name: "Elf", level: 2).version != plain.version)
        #expect(ValueModel(id: id, name: "Elf", bodyHeight: "190").version != plain.version)
    }

    // MARK: - Level-up

    private func model(lines: [String], character: CharacterLevelUpCharacter, saved: ResultBox) -> CharacterLevelUpModel {
        let rule = creationRule(lines, name: "Level up")
        return CharacterLevelUpModel(steps: CharacterLevelUpSteps(
            rules: { [CharacterCreationRuleChoice(id: rule.id, name: rule.name)] },
            rule: { _ in rule },
            tables: { _ in [] },
            character: { _ in character },
            apply: { saved.result = $0; return true }
        ))
    }

    private final class ResultBox {
        var result: CharacterLevelUpResult?
    }

    @Test("A level-up adds to what the Character has and raises the level by one")
    func addsToValues() {
        let box = ResultBox()
        let character = CharacterLevelUpCharacter(
            id: UUID(), name: "Elf", level: 3,
            values: ["lk": "18", "talent": "Aim", "stufe": "3"], names: ["lk": "LK", "talent": "Talent", "stufe": "Stufe"]
        )
        let sut = model(
            lines: ["⚙ add 2 to LK", "⚙ choose Talent from Aim; Block", "⚙ add 1 to PP if Stufe = 4"],
            character: character, saved: box
        )

        sut.begin(characterId: character.id)
        sut.apply()

        #expect(box.result?.level == 4)
        let changes = Dictionary(uniqueKeysWithValues: (box.result?.changes ?? []).map { ($0.id, $0.new) })
        #expect(changes == ["lk": "20", "talent": "Aim, Block", "stufe": "4", "pp": "1"])
        #expect(!sut.isPresented)
    }

    @Test("Only the level-up Rules in the folder of the Character's creation Rule are offered")
    func rulesOfTheSystem() {
        let first = UUID(), second = UUID()
        let creation = CharacterCreationRuleChoice(id: UUID(), name: "Erschaffung", folderId: second)
        let levelUps = [first, second].map { CharacterCreationRuleChoice(id: UUID(), name: "Erfahrung", folderId: $0) }
        let madeWithIt = CharacterLevelUpCharacter(id: UUID(), name: "Elf", level: 1, ruleIds: [creation.id])
        let handMade = CharacterLevelUpCharacter(id: UUID(), name: "Ork", level: 1)
        let sut = CharacterLevelUpModel(steps: CharacterLevelUpSteps(
            rules: { levelUps },
            creationRules: { [creation] },
            rule: { _ in nil },
            tables: { _ in [] },
            character: { $0 == madeWithIt.id ? madeWithIt : handMade },
            apply: { _ in true }
        ))

        sut.begin(characterId: madeWithIt.id)
        #expect(sut.rules == [levelUps[1]])

        sut.isPresented = false
        sut.begin(characterId: handMade.id)
        #expect(sut.rules == levelUps)
    }

    @Test("A calculated value gets what a level adds on top of its formula, and is never set")
    func formulas() {
        var character = CharacterLevelUpCharacter(id: UUID(), name: "Elf", level: 1)
        character.formulas = ["abwehr", "lk"]
        character.names = ["abwehr": "Abwehr", "lk": "LK"]
        let sut = model(lines: ["⚙ add 2 to Abwehr", "⚙ set LK = 30"], character: character, saved: ResultBox())

        sut.begin(characterId: character.id)

        #expect(sut.changes == [CharacterLevelUpChange(name: "Abwehr", old: "", new: "+2", isAddition: true)])
    }

    @Test("An amount goes into the number a formula ends with", arguments: [
        ("[a](b)*2+10", 2, "[a](b)*2+12"), ("[a](b)*2", 2, "[a](b)*2+2"), ("[a](b)-2", 2, "[a](b)"),
        ("[a](b)*-2", 2, "[a](b)*-2+2"), ("([a](b)+1)", -1, "([a](b)+1)-1")
    ])
    func addingToFormula(formula: String, amount: Int, expected: String) {
        #expect(CharacterRootModel.adding(amount, to: formula) == expected)
    }

    @Test("The highest level cannot be raised")
    func highestLevel() {
        let box = ResultBox()
        let character = CharacterLevelUpCharacter(id: UUID(), name: "Elf", level: 30, values: ["lk": "18"], names: ["lk": "LK"])
        let sut = model(lines: ["⚙ add 2 to LK"], character: character, saved: box)

        sut.begin(characterId: character.id)
        sut.apply()

        #expect(!sut.canApply)
        #expect(box.result == nil)
    }

    @Test("Saving changes only the base of a number, adds what is missing and sets the level")
    func savesIntoTheCharacter() async throws {
        let root = try await MockRoot.importTestData()
        try await MockRoot.resetTestData(for: root)
        let characterRoot = root
        let id = UUID()
        characterRoot.itemController.replace(
            model: ValueModel(id: id, name: "Elf", entries: [ValueEntryModel(id: UUID(), name: "LK", type: .number, value: "18|-3")]),
            isInsert: true
        )

        let read = try #require(characterRoot.levelUpCharacter(id))
        #expect(read.values == ["lk": "18"])
        #expect(characterRoot.applyLevelUp(CharacterLevelUpResult(
            characterId: id, level: 2,
            changes: [CharacterLevelUpChange(name: "LK", old: "18", new: "20"), CharacterLevelUpChange(name: "PP", old: "", new: "1")]
        )))

        let saved = try #require(characterRoot.itemController.itemSync(for: id))
        #expect(saved.level == 2)
        #expect(saved.entries.map(\.value) == ["20|-3", "1"])
    }

    @Test("Saving an addition keeps the formula and the damage")
    func savesAddition() async throws {
        let root = try await MockRoot.importTestData()
        try await MockRoot.resetTestData(for: root)
        let id = UUID()
        let base = ValueEntryModel(id: UUID(), name: "Con", type: .number, value: "12")
        let model = ValueModel(id: id, name: "Elf", entries: [base])
        let link = model.url(linkNumber: 0, entryId: base.id)
        model.entries.append(ValueEntryModel(id: UUID(), name: "HP", type: .number, value: "\(link)*2+10|-3"))
        root.itemController.replace(model: model, isInsert: true)

        #expect(try #require(root.levelUpCharacter(id)).formulas == ["hp"])
        #expect(root.applyLevelUp(CharacterLevelUpResult(
            characterId: id, level: 2, changes: [CharacterLevelUpChange(name: "HP", old: "", new: "+2", isAddition: true)]
        )))

        let saved = try #require(root.itemController.itemSync(for: id))
        let health = saved.entries[1]
        #expect(health.value == "\(link)*2+12|-3")
        #expect(root.linkController.calculate(entry: health) == "33")
    }
}
