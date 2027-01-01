// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

@testable import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import RuleRPG

/// The steps a PDF import saves once Tables became list Rules.
@Suite("Rule PDF steps with list Rules")
@MainActor
struct RulePdfListStepTests {

    private func plan(_ name: String, entries: [(name: String, text: String)] = []) -> CharacterRuleListPlan {
        CharacterRuleListPlan.proposed(listName: name, entries: entries, hints: CharacterRuleSheetHints(), language: "de")
    }

    private func derivation() -> RulePdfDerivation {
        RulePdfDerivation(creation: [
            RulePdfDerivedStep(paragraph: 0, title: "GM", step: RuleStep(kind: .set, name: "GM", expression: "10")),
            RulePdfDerivedStep(
                paragraph: 1, title: "Talent", step: RuleStep(kind: .choice, name: "Talente", tables: [RuleStepTable(link: "table:0")])
            )
        ])
    }

    @Test("A talent step takes from the list and writes under it; creation buys a weapon with the money")
    func wires() throws {
        let lists = [
            RulePdfMadeList(link: "talents", plan: plan("Talente")),
            RulePdfMadeList(link: "weapons", plan: plan("Waffen", entries: [("Dolch", "Preis: 2GM")]))
        ]

        let result = RuleRootModel.usingLists(derivation(), names: ["Talente"], lists: lists, lastParagraph: 5, language: "de")

        let talent = result.creation[1]
        #expect(talent.step.tables == [RuleStepTable(link: "talents")])
        #expect(talent.substeps.map(\.step.kind) == [.write])
        let weapon = try #require(result.creation.last)
        #expect(result.creation.count == 3)
        #expect(weapon.step.tables == [RuleStepTable(link: "weapons")])
        #expect(weapon.step.paidFrom == "GM")
        #expect(weapon.step.priceLine == "Preis")
        #expect(weapon.paragraph == 0)
    }

    @Test("A step with a write sub-step is saved as a group with it")
    func saved() throws {
        let derived = RuleRootModel.usingLists(
            derivation(), names: ["Talente"], lists: [RulePdfMadeList(link: "talents", plan: plan("Talente"))], lastParagraph: 1,
            language: "de"
        )
        let chapter = RulePdfChapter(kind: .creation, title: "Erschaffung", paragraphs: [])

        let entries = RuleRootModel.ruleEntries(
            of: RulePdfWrittenChapter(chapter: chapter, steps: []), derived: derived.creation, links: ["table"],
            tableNames: ["Talente"], rows: [[]], tablesLabel: "Tabellen", listTables: ["table"]
        ).entries

        let group = try #require(entries.first { $0.kind == .group })
        #expect(group.step?.kind == .choice)
        let child = try #require(entries.first { $0.parentId == group.id })
        #expect(child.step == RuleStep(kind: .write, name: "Talente"))
    }
}

#endif
