// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG

/// The values the rows of a rulebook's Tables write, and the list Rules made from them.
@MainActor
@Suite("Values of Table rows")
struct CharacterRuleRowValuesTests {
    typealias Value = CharacterRuleRowValues.Value

    @Test("A row of a price table gives each cell with its name; a cell that lost its name stays without one", arguments: [
        ("WB: +1, D, Preis: 6GM", [Value(name: "WB", value: "+1"), Value(name: "", value: "D"), Value(name: "Preis", value: "6GM")]),
        ("D, Preis: 2SM", [Value(name: "", value: "D"), Value(name: "Preis", value: "2SM")]),
        ("A: D, Preis: 1KM", [Value(name: "A", value: "D"), Value(name: "Preis", value: "1KM")]),
        (
            "PA: +2, Besonderes: Laufen -0,5m, K, Preis: 10GM",
            [Value(name: "PA", value: "+2"), Value(name: "Besonderes", value: "Laufen -0,5m"), Value(name: "", value: "K"), Value(name: "Preis", value: "10GM")]
        ),
        (
            "WB: +3, Besonderes: Initiative -4, Gegnerabwehr -2, K, Preis: 15GM",
            [Value(name: "WB", value: "+3"), Value(name: "Besonderes", value: "Initiative -4, Gegnerabwehr -2"), Value(name: "", value: "K"), Value(name: "Preis", value: "15GM")]
        )
    ])
    func priceTable(content: String, expected: [CharacterRuleRowValues.Value]) {
        #expect(CharacterRuleRowValues.values(in: content) == expected)
    }

    @Test("A spell gives the names in one line; its other lines are words")
    func spell() {
        let content = """
        Weiß 10, Grau 8
        Preis: 650GM ZB: +0 Dauer: VE x 2 Kampfrunden Distanz: Berühren Effekt: Dieser Zauber heilt.
        Selbst abgetrennte Gliedmaßen lassen sich anfügen.
        """

        #expect(CharacterRuleRowValues.values(in: content) == [
            Value(name: "Preis", value: "650GM"), Value(name: "ZB", value: "+0"),
            Value(name: "Dauer", value: "VE x 2 Kampfrunden"), Value(name: "Distanz", value: "Berühren"),
            Value(name: "Effekt", value: "Dieser Zauber heilt.")
        ])
    }

    @Test("Classes, links and prose are no values", arguments: [
        "KRI 4 (III), SPÄ 1 (III)", "[Axt](RPG://TABLES/x)", "Der Charakter ist ein geübter Kletterer: er fällt nie.", ""
    ])
    func noValues(content: String) {
        #expect(CharacterRuleRowValues.values(in: content) == [])
    }

    @Test("Long texts and names of a single row start switched off; lines follow the review")
    func columns() {
        let long = String(repeating: "Ein langer Text. ", count: 8)
        let rows = [
            "D, ZB: +0 Effekt: \(long)",
            "K, ZB: -2 Effekt: \(long)",
            "ZB: +1 Effekt: \(long) Beispiel: kurz"
        ].map(CharacterRuleRowValues.values(in:))

        var columns = CharacterRuleRowValues.columns(of: [rows])

        #expect(columns.map(\.found) == ["", "ZB", "Effekt", "Beispiel"])
        #expect(columns.map(\.isOn) == [true, true, false, false])
        #expect(columns.map(\.count) == [2, 3, 3, 1])
        // A value without a name is kept once it gets one.
        #expect(CharacterRuleRowValues.lines(of: rows[0], columns: columns) == ["ZB: +0"])
        columns[0].name = "Verfügbarkeit:"
        columns[1].name = "Bonus"
        #expect(CharacterRuleRowValues.lines(of: rows[0], columns: columns) == ["Verfügbarkeit: D", "Bonus: +0"])
    }

    @Test("Each chosen Table becomes a list; a list of that name gets the new rows only")
    func newRules() {
        let weapons = CharacterRuleTableChoice(id: UUID(), name: "Waffen")
        let spells = CharacterRuleTableChoice(id: UUID(), name: "Zauber")
        let tables = [
            weapons.id: CharacterRuleTable(
                link: weapons.link, name: "Waffen", rows: [("Axt", "WB: +1, Preis: 6GM"), ("Dolch", "WB: +0, Preis: 2GM")],
                entryIds: ["axt": UUID(), "dolch": UUID()]
            ),
            spells.id: CharacterRuleTable(
                link: spells.link, name: "Zauber", rows: [("Blitz", "Weiß 10\nPreis: 310GM ZB: +3")], entryIds: ["blitz": UUID()]
            )
        ]
        let existingId = UUID()
        let newId = UUID()
        var rules: [UUID: [CharacterCreationRule.Step]] = [
            existingId: [CharacterCreationRule.Step(id: UUID(), title: "Axt", text: "", step: RuleStep(kind: .listEntry))]
        ]
        var created: [String] = []
        let model = CharacterRuleListFillModel(ruleId: nil, tables: [weapons, spells], steps: CharacterRuleListSteps(
            table: { tables[$0.id] },
            rule: { id in rules[id].map { CharacterCreationRule(id: id, name: "", steps: $0) } },
            save: { rules[$1] = $0 },
            lists: { [CharacterCreationRuleChoice(id: existingId, name: "waffen")] },
            create: { name in
                created.append(name)
                rules[newId] = []
                return newId
            }
        ))

        model.selection = [weapons.id, spells.id]
        #expect(model.entryCount == 2)
        #expect(model.ruleCount == 2)
        #expect(model.classes.map(\.short) == ["Weiß"])
        #expect(model.columns.map(\.found) == ["WB", "Preis", "ZB"])
        model.classes[0].value = "Heiler"
        model.fill()

        #expect(created == ["Zauber"])
        #expect(rules[existingId]?.map(\.title) == ["Axt", "Dolch"])
        #expect(rules[existingId]?.last?.text.hasSuffix("\nWB: +0\nPreis: 2GM") == true)
        #expect(rules[newId]?.map(\.title) == ["Blitz"])
        #expect(rules[newId]?.first?.text.hasSuffix("\nPreis: 310GM\nZB: +3") == true)
        #expect(rules[newId]?.first?.step?.requirements.map(\.value) == ["Heiler"])
        #expect(rules[newId]?.first?.step?.requirements.map(\.level) == [10])
    }
}

#endif
