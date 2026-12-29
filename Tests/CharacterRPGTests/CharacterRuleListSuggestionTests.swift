// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import CharacterRPG

/// Which Tables of a book a PDF import proposes as list Rules.
@MainActor
@Suite("Proposed list Rules")
struct CharacterRuleListSuggestionTests {
    private func table(_ name: String, _ content: String, rows: Int = 8, isDice: Bool = false) -> CharacterRuleListCandidate {
        CharacterRuleListCandidate(name: name, rows: (1...rows).map { ("\(name) \($0)", content) }, page: 1, isDice: isDice)
    }

    private let texts = [
        "9. TALENT WÄHLEN", "Jedes der Talente kostet 1TP.", "Schlagen = KÖR + ST + WB, Laufen = AGI/2 + 1.",
        "Laufen 4m. Zwerge bringen viele Kulturen hervor. Heilende Hand, Tiere besänftigen.",
    ]

    @Test("Catalogues the chapters name, or whose value a formula uses, are proposed")
    func suggested() {
        let candidates = [
            table("Talentbeschreibungen", "KRI 4 (III)"),
            // Named nowhere, but a formula uses its weapon bonus.
            table("Nahkampf", "WB: +1, Preis: 6GM"),
            // Named once only.
            table("Tiere", "A: D, Preis: 8GM"),
            table("Kultur", "Volk: M"),
            // Named often, but a formula gives this value.
            table("Laufen", "Ebene: 1,6km"),
            // Named, but nothing to take from: no values, too short, or a die.
            table("Talente der Grundklassen", "Aderschlitzer Akrobat Ausweichen"),
            table("Talente", "KRI 1", rows: 6),
            table("Talente nach Würfelwurf", "KRI 1", isDice: true),
            // The first of two Tables of one name.
            table("Talentbeschreibungen", "KRI 2 (I)"),
        ]

        #expect(CharacterRuleListSuggestion.suggested(candidates, texts: texts, computed: ["Laufen"]) == [0, 1])
    }

    @Test("The proposal is ticked from the start and can be changed")
    func choice() {
        let choice = CharacterRuleListImportChoice(
            candidates: [table("Talente", "KRI 4 (III)\nZB: +1"), table("Sonstiges", "Preis: 1GM")], texts: texts, computed: []
        )

        #expect(choice.suggested == [0])
        #expect(choice.selection == [0])
        #expect(choice.model.classes.map(\.short) == ["KRI"])
        #expect(choice.model.columns.map(\.found) == ["ZB"])
        choice.selection = [1]
        #expect(choice.model.columns.map(\.found) == ["Preis"])
    }
}

#endif
