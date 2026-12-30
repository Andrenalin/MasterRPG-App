// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import Foundation
import Testing

@testable import CharacterRPG
@testable import CoreRPG
@testable import DiceRPG
@testable import PdfRPG
@testable import PhotoRPG
@testable import TableRPG

@Suite("Code audit 32: Characters")
@MainActor
struct CodeAudit32CharacterTests {
    @Test("Points leave words and fractions as they are, and an empty number gets its bonus")
    func pointsOnWords() {
        var random = SeededGenerator(seed: 3)
        var run = CharacterRuleRun(
            actions: ruleActions(["⚙ spread 4 on A, B", "⚙ add 2 to C", "⚙ add 2 to D"]),
            base: ["b": "12.5", "c": "", "d": "5 (10)"]
        )

        run.rollAll(using: &random)

        #expect(run.values["b"] == "12.5")
        #expect(run.values["c"] == "2")
        #expect(run.values["d"] == "5 (10)")
    }

    @Test("A formula is calculated with its parentheses", arguments: [
        ("(4 + 6) / 2", 5.0), ("2*(3+(4-1))", 12.0), ("4-(2-6)", 8.0), ("5-(-3)", 8.0), ("-(2-5)", 3.0), ("(7)", 7.0),
    ])
    func parentheses(formula: String, result: Double) {
        #expect(Calculator.calculate(formula) == result)
    }

    @Test("What is no formula stays none", arguments: ["2(3)", "(2)(3)", "(2+3", "2+3)", "()", "5 (10)"])
    func brokenParentheses(formula: String) {
        #expect(Calculator.calculate(formula) == nil)
    }

    @Test("A locked choice stays locked in the run of another level")
    func locksAreCarried() throws {
        let lines = ["⚙ choose Klasse from Krieger; Zauberer; Heiler; Dieb; Barde"]
        var random = SeededGenerator(seed: 1)
        var old = CharacterRuleRun(actions: ruleActions(lines))
        old.rollAll(using: &random)
        old.change(try #require(old.slots.first).id, to: .choice(["Barde"]), using: &random)

        // The step before it is new, so the locked one stands at another place.
        var new = CharacterRuleRun(actions: ruleActions(["⚙ choose Volk from Elf; Zwerg"] + lines))
        new.keepLocks(of: old)
        new.rollAll(using: &random)

        #expect(new.values["klasse"] == "Barde")
        #expect(new.locked == [try #require(new.slots.last).id])
    }

    @Test("Reading a Rule again keeps a step made by hand")
    func handMadeStepStays() {
        let byHand = CharacterCreationRule.Step(
            id: UUID(), title: "", text: "", step: RuleStep(kind: .set, name: "Gold", expression: "1")
        )
        let rule = CharacterCreationRule(id: UUID(), name: "R", steps: [byHand])

        let steps = CharacterGeneratorModel.steps(applying: CharacterRuleReading(steps: [:]), to: rule)

        #expect(steps == [byHand])
    }

    @Test("The formulas of a battle clone read the clone's own entries")
    func cloneFormulas() throws {
        let root = makeRoot()
        let templateId = UUID()
        let body = ValueEntryModel(id: UUID(), name: "Body", type: .number, value: "4")
        let template = ValueModel(id: templateId, name: "Goblin", entries: [body])
        template.entries.append(ValueEntryModel(
            id: UUID(), name: "Defense", type: .number, value: template.url(linkNumber: 0, entryId: body.id)
        ))
        root.itemController.replace(model: template, isInsert: true)
        let sut = root.gameController

        let cloneId = try #require(sut.createBattleCharacterCopy(for: templateId))
        let clone = try #require(sut.battleCharacterCopy(for: cloneId))

        let formula = try #require(clone.entries.last?.value)
        #expect(formula.contains(cloneId.uuidString))
        #expect(!formula.contains(templateId.uuidString))
        #expect(root.itemController.itemSync(for: templateId)?.entries.last?.value.contains(templateId.uuidString) == true)
    }

    @Test("A portrait is registered, and a deleted Character gets none")
    func portraitLink() {
        let root = makeRoot()
        let id = UUID()
        root.itemController.replace(model: ValueModel(id: id, name: "Elf"), isInsert: true)
        let photoId = UUID()

        root.setPortrait(photoId, ofCharacter: id)
        let missing = UUID()
        root.setPortrait(photoId, ofCharacter: missing)

        #expect(root.itemController.itemSync(for: id)?.photoId == photoId)
        let register = root.itemController.linkRegisterController.model
        #expect(register.sourceItems[id]?.map(\.destination.itemId) == [photoId])
        #expect(!root.itemController.itemDataModel.items.contains(missing))
    }

    @Test("The header editor saves only the traits that were changed in it")
    func changedTraitsOnly() {
        let opened = CharacterTraits(level: 1, bodyHeight: "170", vision: .normal)
        var edited = opened
        edited.vision = .dark
        let now = CharacterTraits(level: 2, bodyHeight: "180", vision: .normal)

        #expect(edited.applying(changesSince: opened, to: now) == CharacterTraits(level: 2, bodyHeight: "180", vision: .dark))
    }

    @Test("A page of a web site is told from a file")
    func webPage() {
        #expect(FileUrl.isStartOfWebPage(Data("\u{FEFF}\n <!DOCTYPE html><html>".utf8)))
        #expect(FileUrl.isStartOfWebPage(Data("<html lang=\"de\">".utf8)))
        #expect(!FileUrl.isStartOfWebPage(Data("<?xml version=\"1.0\"?><svg>".utf8)))
        #expect(!FileUrl.isStartOfWebPage(Data("%PDF-1.7 <html>".utf8)))
    }

    private func makeRoot() -> CharacterRootModel {
        let diceRoot = DiceRootModel.testRoot()
        let pdfRoot = PdfRootModel.testRoot()
        let photoRoot = PhotoRootModel.testRoot()
        let tableRoot = TableRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot)
        return CharacterRootModel.testRoot(diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, tableRoot: tableRoot)
    }
}
#endif
