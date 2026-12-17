// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// The small text checks the reader and the phases share.
@Suite("Character sheet text checks")
struct CharacterSheetTextChecksTests {
    typealias Checks = CharacterSheetPairVerifier

    @Test("A colon after the label is dropped")
    func trimsLabels() {
        #expect(Checks.trimmedLabel("  VOLK: ") == "VOLK")
        #expect(Checks.trimmedLabel("Name =") == "Name")
        #expect(Checks.trimmedLabel("Stärke") == "Stärke")
    }

    @Test("Text is folded without case, accents and width, a decimal comma as a point")
    func folds() {
        #expect(Checks.folded("  Stärke   3,5 ") == "starke 3.5")
    }

    @Test("A printed formula is a caption, not a value")
    func formulaCaptions() {
        #expect(Checks.looksLikeFormulaCaption("KÖR+HÄ+PA"))
        #expect(Checks.looksLikeFormulaCaption("(AGI/2)+1"))
        #expect(!Checks.looksLikeFormulaCaption("Zwerg"))
        #expect(!Checks.looksLikeFormulaCaption("1W6+2"))
    }

    @Test("Placeholders are not values")
    func placeholders() {
        for text in ["", "-", "___", "n/a", "keine"] { #expect(Checks.isPlaceholder(text), "\(text)") }
        #expect(!Checks.isPlaceholder("Zwerg"))
    }

    @Test("A plain number is a number, a plus sign and text are not")
    func numbers() {
        #expect(CharacterSheetEntries.normalizedNumber("12") == "12")
        #expect(CharacterSheetEntries.normalizedNumber("3,5") == "3.5")
        #expect(CharacterSheetEntries.normalizedNumber("-2") == "-2")
        #expect(CharacterSheetEntries.normalizedNumber("12 (1W6)") == nil)
        #expect(CharacterSheetEntries.entry(name: "Stärke", value: "14").kind == .number)
    }

    @Test("A value gets the type of what it is: a whole number, a decimal, otherwise text", arguments: [
        ("14", CharacterTemplate.ValueKind.number, "14"),
        ("-2", .number, "-2"),
        ("+2", .number, "2"),
        ("3,5", .decimal, "3.5"),
        ("3.5", .decimal, "3.5"),
        ("12 (1W6)", .text, "12 (1W6)"),
        ("Zwerg", .text, "Zwerg"),
        ("1W6+2", .text, "1W6+2"),
        ("", .text, ""),
        ("3.", .text, "3."),
    ])
    func types(value: String, kind: CharacterTemplate.ValueKind, stored: String) {
        let entry = CharacterSheetEntries.entry(name: "X", value: value)
        #expect(entry.kind == kind)
        #expect(entry.value == stored)
    }

    @Test("A formula is calculated by the usual rules, a base and a modifier add up, rubbish is no formula", arguments: [
        ("5+10", 15.0), ("2+3*4", 14.0), ("(2+3)*4", 20.0), ("10/4", 2.5), ("-3+5", 2.0), ("5|3", 8.0), ("2 * (1 + 1.5)", 5.0),
    ])
    func formulas(text: String, expected: Double) {
        #expect(CharacterSheetFormula.evaluate(text) == expected)
        for rubbish in ["", "5+", "1/0", "abc", "(2", "2 3", "{0}+1"] { #expect(CharacterSheetFormula.evaluate(rubbish) == nil, "\(rubbish)") }
    }

    @Test("Keys start uppercase and go on lowercase, abbreviations of up to three letters stay uppercase", arguments: [
        ("VOLK", "Volk"),
        ("ERFAHRUNGSPUNKTE", "Erfahrungspunkte"),
        ("GRÖSSE", "Grösse"),
        ("HIT POINTS", "Hit Points"),
        ("KÖR", "KÖR"),
        ("HP", "HP"),
        ("SR", "SR"),
        ("ALT", "Alt"),
        ("gespielt von", "Gespielt von"),
        ("Gespielt von", "Gespielt von"),
        ("Stärke", "Stärke"),
        ("KÖR+HÄ+PA", "KÖR+HÄ+PA"),
        ("NSC-BEGLEITER", "NSC-Begleiter"),
        ("WAFFE 2", "Waffe 2"),
        ("1W6", "1W6"),
    ])
    func keyCase(key: String, expected: String) {
        #expect(CharacterSheetKeyCase.normalized(key) == expected)
    }

    @Test("A table row's name and the headers in its value are keys, the values stay as written")
    func keyCaseInPairs() {
        let row = CharacterSheetPair(label: "HAMMER", value: "WB: +1; GESAMT: 8; BESONDERES: -1 GEGNERABWEHR", page: 1, table: "WAFFEN")
        let normalized = CharacterSheetKeyCase.normalized(row)
        #expect(normalized.label == "Hammer")
        #expect(normalized.value == "WB: +1; Gesamt: 8; Besonderes: -1 GEGNERABWEHR")
        #expect(normalized.table == "WAFFEN")

        let plain = CharacterSheetKeyCase.normalized(CharacterSheetPair(label: "VOLK", value: "ZWERG", page: 1))
        #expect(plain.label == "Volk")
        #expect(plain.value == "ZWERG")
    }
}


@Suite("Character sheet value links")
@MainActor
struct CharacterSheetValueLinksTests {
    private func template(_ entries: [CharacterTemplate.Entry]) -> CharacterTemplate {
        CharacterTemplate(sections: [CharacterTemplate.Section(title: "", entries: entries)])
    }

    private func hitPoints(_ text: String = "{0}+10", of names: [String] = ["Körper"]) -> CharacterTemplate.Entry {
        CharacterTemplate.Entry(
            name: "Lebenskraft", kind: .number, supportsDice: false,
            formula: CharacterTemplate.Formula(text: text, referenceNames: names)
        )
    }

    private func entries(_ pairs: [(String, String)], template: CharacterTemplate?) async -> [CharacterImportResult.Entry] {
        let result = await CharacterSheetImport.result(
            from: pairs.map { CharacterSheetPair(label: $0.0, value: $0.1, page: 1) },
            template: template
        )
        return result.sections.flatMap(\.entries)
    }

    @Test("A formula the sheet's numbers prove is kept, with the entries it links to")
    func validated() async throws {
        let all = await entries([("Körper", "5"), ("Lebenskraft", "15")], template: template([hitPoints()]))
        let body = try #require(all.first { $0.name == "Körper" })
        let life = try #require(all.first { $0.name == "Lebenskraft" })
        #expect(life.formula == CharacterImportResult.Formula(text: "{0}+10", references: [body.id]))
        #expect(life.value == "15")
        #expect(body.formula == nil)
    }

    @Test("A formula the numbers do not prove is nothing: another result, a missing or double entry, a text")
    func notValidated() async {
        let reference = template([hitPoints()])
        for sheet in [
            [("Körper", "5"), ("Lebenskraft", "16")],
            [("Lebenskraft", "15")],
            [("Körper", "5"), ("Lebenskraft", "viel")],
            [("Körper", "Zwerg"), ("Lebenskraft", "15")],
        ] {
            let all = await entries(sheet, template: reference)
            #expect(all.allSatisfy { $0.formula == nil }, "\(sheet)")
        }
        // The name is on the sheet twice, in two groups: which one is meant is not known.
        let twice = await CharacterSheetImport.result(
            from: [
                CharacterSheetPair(label: "Körper", value: "5", page: 1), CharacterSheetPair(label: "Lebenskraft", value: "15", page: 1),
                CharacterSheetPair(label: "Körper", value: "6", page: 1, table: "TALENT"),
            ],
            template: reference
        )
        #expect(twice.sections.flatMap(\.entries).allSatisfy { $0.formula == nil })
        let none = await entries([("Körper", "5"), ("Lebenskraft", "15")], template: nil)
        #expect(none.allSatisfy { $0.formula == nil })
    }

    @Test("A number entry truncates the result like the Character, a decimal entry does not")
    func truncation() async {
        let half = CharacterTemplate.Entry(name: "Hälfte", kind: .number, supportsDice: false, formula: .init(text: "{0}/2", referenceNames: ["Körper"]))
        let truncated = await entries([("Körper", "5"), ("Hälfte", "2")], template: template([half]))
        #expect(truncated.first { $0.name == "Hälfte" }?.formula != nil)

        let decimal = CharacterTemplate.Entry(name: "Hälfte", kind: .decimal, supportsDice: false, formula: .init(text: "{0}/2", referenceNames: ["Körper"]))
        let exact = await entries([("Körper", "5"), ("Hälfte", "2,5")], template: template([decimal]))
        #expect(exact.first { $0.name == "Hälfte" }?.formula != nil)
        let wrong = await entries([("Körper", "5"), ("Hälfte", "3")], template: template([decimal]))
        #expect(wrong.first { $0.name == "Hälfte" }?.formula == nil)
    }

    @Test("Two entries that calculate each other do not both link")
    func circle() async {
        let a = CharacterTemplate.Entry(name: "A", kind: .number, supportsDice: false, formula: .init(text: "{0}+0", referenceNames: ["B"]))
        let b = CharacterTemplate.Entry(name: "B", kind: .number, supportsDice: false, formula: .init(text: "{0}+0", referenceNames: ["A"]))
        let all = await entries([("A", "3"), ("B", "3")], template: template([a, b]))
        #expect(all.filter { $0.formula != nil }.count == 1)
    }

    @Test("A linked entry is found by its visible name")
    func visibleName() {
        #expect(CharacterSheetValueLinks.visibleName("[Flink](masterrpg://table/1)") == "Flink")
        #expect(CharacterSheetValueLinks.visibleName("Flink") == "Flink")
    }
}

#endif
