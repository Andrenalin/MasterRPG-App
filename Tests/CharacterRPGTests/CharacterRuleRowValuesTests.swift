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

    private static let healing = "Zauber, Heiler 10: Preis: 650GM, ZB: +0, Dauer: Augenblicklich, Distanz: Berühren, "
        + "Abklingzeit: 24 Stunden, Effekt: Dieser Zauber heilt sämtliche Verletzungen und schließt jede noch so große "
        + "Wunde, ohne Narben zu hinterlassen. Selbst abgetrennte Gliedmaßen (sofern nicht mehr als W20 Stunden "
        + "abgetrennt) lassen sich mit diesem Spruch wieder anfügen."

    private static let light = "Zauber, Heiler 1, Zauberer 4: Preis: 10GM, ZB: +1, Dauer: 2 Runden, Distanz: 5m, "
        + "Abklingzeit: 10 Runden, Effekt: Ein Licht erscheint an der Spitze des Stabes und leuchtet weit in die Dunkelheit."

    /// The review of a Table "Zauber" with the two rows above.
    private func tableImport(
        existing: [CharacterCreationRule.Step] = [], imported: @escaping @MainActor (CharacterRuleTableImport) -> Void = { _ in }
    ) -> CharacterRuleTableImportModel {
        let spells = CharacterRuleTableChoice(id: UUID(), name: "Zauber")
        let table = CharacterRuleTable(
            link: spells.link, name: "Zauber", rows: [("Heilung", Self.healing), ("Licht", Self.light)],
            entryIds: ["heilung": UUID(), "licht": UUID()]
        )
        let listId = UUID()
        let model = CharacterRuleTableImportModel(tables: [spells], steps: CharacterRuleListSteps(
            table: { _ in table },
            rule: { id in CharacterCreationRule(id: id, name: "", steps: existing) },
            save: { _, _ in Issue.record("The list is saved with its Rules") },
            lists: { existing.isEmpty ? [] : [CharacterCreationRuleChoice(id: listId, name: "zauber")] },
            importTable: imported
        ))
        model.tableId = spells.id
        return model
    }

    @Test("A spell row gives its type, class and the named values; level and the long text start unchecked")
    func scans() {
        let model = tableImport()

        let checked = model.fields.filter { $0.isOn && !$0.name.isEmpty }
        #expect(checked.map(\.name) == ["Type", "Class", "Preis", "ZB", "Dauer", "Distanz", "Abklingzeit"])
        #expect(model.fields.filter { !$0.isOn }.map(\.name).contains("Effekt"))
        #expect(model.fields.filter { !$0.isOn }.map(\.name).contains("Level"))
        #expect(model.classes.map(\.short) == ["Heiler", "Zauberer"])
        #expect(model.entryCount == 2)
    }

    @Test("A row is saved with the checked values alone, its Table link and who may take it")
    func newRules() {
        var imported: [CharacterRuleTableImport] = []
        let model = tableImport { imported.append($0) }

        model.fill()

        let entry = imported.first?.entries.first
        #expect(imported.first?.name == "Zauber")
        #expect(entry?.name == "Heilung")
        #expect(entry?.tableLink?.isEmpty == false)
        #expect(entry?.values.map { "\($0.name): \($0.value)" } == [
            "Type: Zauber", "Class: Heiler", "Preis: 650GM", "ZB: +0", "Dauer: Augenblicklich", "Distanz: Berühren",
            "Abklingzeit: 24 Stunden"
        ])
        #expect(entry?.requirements == [RuleStepRequirement(name: "Class", value: "Heiler", level: 10)])
        #expect(imported.first?.entries.last?.values.first { $0.name == "Class" }?.value == "Heiler, Zauberer")
    }

    @Test("Fields can be renamed, and own ones are read from each row or take one value for all")
    func ownFields() throws {
        var imported: [CharacterRuleTableImport] = []
        let model = tableImport { imported.append($0) }
        let type = try #require(model.fields.firstIndex { $0.id == CharacterRuleTableScan.typeId })
        model.fields[type].name = "Zaubertype"
        let classField = try #require(model.fields.firstIndex { $0.id == CharacterRuleTableScan.classId })
        model.fields[classField].name = "Klasse"
        for index in model.fields.indices where !["Zaubertype", "Klasse"].contains(model.fields[index].name) {
            model.fields[index].isOn = false
        }
        model.addField(name: "Quelle:", value: "Regelbuch")
        model.addField(name: "W20", value: "")
        model.addField(name: "zb", value: "")

        model.fill()

        let entry = imported.first?.entries.first
        #expect(entry?.values.map(\.name) == ["Zaubertype", "Klasse", "ZB", "Quelle", "W20"])
        #expect(entry?.values.map(\.value) == ["Zauber", "Heiler", "+0", "Regelbuch", "Stunden abgetrennt) lassen sich mit diesem Spruch wieder anfügen."])
        #expect(entry?.requirements.map(\.name) == ["Klasse"])
    }

    @Test("Rows that the list of the Table's name has already are left out")
    func knownRows() {
        var imported: [CharacterRuleTableImport] = []
        let model = tableImport(
            existing: [CharacterCreationRule.Step(id: UUID(), title: "Heilung", text: "", step: RuleStep(kind: .listEntry))]
        ) { imported.append($0) }

        #expect(model.entryCount == 1)
        #expect(model.hasKnownRows)
        model.fill()
        #expect(imported.first?.entries.map(\.name) == ["Licht"])
        #expect(imported.first?.listId != nil)
    }

    @Test("The values of a row are found where they stand", arguments: [
        ("Weiß 10\nPreis: 650GM ZB: +0 Dauer: 2 Runden", ["Preis: 650GM", "ZB: +0", "Dauer: 2 Runden"]),
        ("WB: +1, D, Preis: 6GM", ["WB: +1", "D", "Preis: 6GM"]),
        ("**Preis**: 650\nEin Zauber.", ["Preis: 650"])
    ])
    func ranges(content: String, marked: [String]) {
        let shown = content.replacing("**", with: "")
        #expect(CharacterRuleRowValues.ranges(in: shown).map { String(shown[$0.range]) } == marked)
    }
}

#endif
