#if !os(tvOS)
import CoreText
import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// Phases 2 to 5 of the character import (groups, order, links to table entries, dice) without a
/// model and without a library: the lookups are fakes.
@MainActor
struct PhaseTableLookup: CharacterImportTableLookup {
    var names: [String] = []
    /// Entries of tables: what `entryLinks` finds.
    var entries: [CharacterTableEntryLink] = []

    func entryLinks(named names: [String]) async -> [CharacterTableEntryLink] {
        let wanted = Set(names.map { $0.lowercased() })
        return entries.filter { wanted.contains($0.entryName.lowercased()) }
    }

    func tableLinks(matching query: String, limit: Int) async -> [CharacterTableLink] {
        names.filter { $0.localizedStandardContains(query) }.prefix(limit).map {
            CharacterTableLink(name: $0, markdown: "[\($0)](masterrpg://table/\($0.replacingOccurrences(of: " ", with: "-")))")
        }
    }
}

@MainActor
struct PhaseDiceLookup: CharacterImportDiceLookup {
    var existing: [String: UUID] = [:]
    func resolveDice(formula: String) async -> CharacterDiceResolution? {
        let text = formula.lowercased().replacingOccurrences(of: "w", with: "d").replacingOccurrences(of: " ", with: "")
        guard text.wholeMatch(of: #/\d*d\d+([+\-]\d+)?/#) != nil else { return nil }
        let canonical = text.hasPrefix("d") ? "1" + text : text
        if let id = existing[canonical] { return CharacterDiceResolution(id: id, text: canonical, isExisting: true) }
        return CharacterDiceResolution(id: UUID(), text: canonical, isExisting: false)
    }
}

private func entry(_ name: String, in tableId: UUID, _ tableName: String, hints: [String] = []) -> CharacterTableEntryLink {
    CharacterTableEntryLink(
        tableId: tableId, tableName: tableName, hints: hints, entryName: name,
        markdown: "[\(name)](masterrpg://table/\(tableId)/\(name))"
    )
}

private func pair(_ label: String, _ value: String = "", table: String = "", page: Int = 1) -> CharacterSheetPair {
    CharacterSheetPair(label: label, value: value, page: page, table: table)
}

@Suite("Character sheet groups")
struct CharacterSheetGroupingTests {
    @Test("A table is a group by its title, a plain label by the common words")
    func kinds() {
        let grouped = CharacterSheetGrouping.group([
            pair("VOLK", "Gassner"), pair("KÖRPER", "5"), pair("ABWEHR", "15"), pair("GOLD", "10"),
            pair("Flink", "RANG: I", table: "TALENT"), pair("Dolch", "WB: +1", table: "WAFFEN"),
            pair("Robe", "PA: 0", table: "RÜSTUNGEN"), pair("Heilende Hand", "ZB: +1", table: "ZAUBER"),
            pair("Seil", "", table: "AUSRÜSTUNG"),
        ])
        let kinds = Dictionary(uniqueKeysWithValues: grouped.groups.map { ($0.kind, $0.pairs.map(\.label)) })
        #expect(kinds[.profile] == ["VOLK"])
        #expect(kinds[.attributes] == ["KÖRPER"])
        #expect(kinds[.battle] == ["ABWEHR"])
        #expect(kinds[.currency] == ["GOLD"])
        #expect(kinds[.talents] == ["Flink"])
        #expect(kinds[.weapons] == ["Dolch"])
        #expect(kinds[.armor] == ["Robe"])
        #expect(kinds[.spells] == ["Heilende Hand"])
        #expect(kinds[.equipment] == ["Seil"])
        #expect(grouped.language == .german)
        #expect(grouped.groups.first { $0.kind == .talents }?.title == "Talente")
    }

    @Test("An English sheet gets English titles")
    func english() {
        let grouped = CharacterSheetGrouping.group([pair("Strength", "14"), pair("Hit Points", "30"), pair("Race", "Elf"), pair("Sword", "1d8", table: "Weapons")])
        #expect(grouped.language == .english)
        #expect(Set(grouped.groups.map(\.title)) == ["Attributes", "Battle Values", "Profile", "Weapons"])
    }

    @Test("A skill printed with its percent is a skill, a table with an unknown title is a group of its own")
    func skillsAndCustom() {
        let grouped = CharacterSheetGrouping.group([pair("Charme (15%)", "50"), pair("Hexe", "I", table: "Flüche")])
        #expect(grouped.groups.map(\.kind) == [.skills, nil])
        #expect(grouped.groups[1].title == "Flüche")
    }

    @Test("A label on no list takes the group of the label before it on the same page")
    func neighbour() {
        let grouped = CharacterSheetGrouping.group([pair("KÖRPER", "5"), pair("Zähigkeit", "3"), pair("ABWEHR", "9"), pair("Tempo", "2", page: 2)])
        #expect(grouped.groups.first { $0.kind == .attributes }?.pairs.map(\.label) == ["KÖRPER", "Zähigkeit"])
        // A new page starts without a neighbour: the profile.
        #expect(grouped.groups.first { $0.kind == .profile }?.pairs.map(\.label) == ["Tempo"])
    }

    @Test("A reference Character's entries go to the reference's group, on top of the common words")
    func template() {
        let template = CharacterTemplate(sections: [
            .init(title: "", entries: [.init(name: "Name", kind: .text, supportsDice: false)]),
            .init(title: "Sphären", entries: [.init(name: "Feuer", kind: .number, supportsDice: false), .init(name: "Wasser", kind: .number, supportsDice: false)]),
        ])
        let grouped = CharacterSheetGrouping.group([pair("Wasser", "3"), pair("KÖRPER", "5"), pair("Feuer", "4"), pair("Name", "Brakka")], template: template)
        let byTitle = Dictionary(uniqueKeysWithValues: grouped.groups.map { ($0.title, $0.pairs.map(\.label)) })
        #expect(byTitle["Sphären"] == ["Wasser", "Feuer"])
        #expect(byTitle[""] == ["Name"])
        #expect(byTitle["Attribute"] == ["KÖRPER"])
    }
}

@Suite("Character sheet order")
struct CharacterSheetOrderingTests {
    @Test("Without a reference the groups come in the order of the kinds")
    func kinds() {
        let grouped = CharacterSheetGrouping.group([
            pair("Seil", table: "AUSRÜSTUNG"), pair("GOLD", "1"), pair("Flink", table: "TALENT"), pair("ABWEHR", "9"),
            pair("Dolch", table: "WAFFEN"), pair("KÖRPER", "5"), pair("VOLK", "Zwerg"), pair("Hexe", table: "Flüche"),
        ])
        let order = CharacterSheetOrdering.ordered(grouped).map(\.kind)
        #expect(order == [.profile, .attributes, .battle, .weapons, .talents, .equipment, .currency, nil])
    }

    @Test("The entries stay in the order of the sheet")
    func entries() {
        let grouped = CharacterSheetGrouping.group([pair("GEIST", "1"), pair("KÖRPER", "2"), pair("AURA", "3")])
        #expect(CharacterSheetOrdering.ordered(grouped)[0].pairs.map(\.label) == ["GEIST", "KÖRPER", "AURA"])
    }

    private func placed(_ label: String, x: Double, y: Double, table: String = "") -> CharacterSheetPair {
        CharacterSheetPair(label: label, value: "1", page: 1, table: table, origin: CGPoint(x: x, y: y))
    }

    @Test("A list in columns is read column by column, a grid row by row")
    func columns() {
        // Skills with their percent: two columns, as the sheet prints them.
        let skills = CharacterSheetGrouping.group([
            placed("Anthropologie (01%)", x: 57, y: 440), placed("Geschichte (05%)", x: 188, y: 440),
            placed("Archäologie (01%)", x: 57, y: 423), placed("Handwerk (05%)", x: 190, y: 423),
            placed("Charme (15%)", x: 58, y: 406), placed("Horchen (20%)", x: 188, y: 406),
        ])
        #expect(CharacterSheetOrdering.ordered(skills)[0].pairs.map(\.label) == [
            "Anthropologie (01%)", "Archäologie (01%)", "Charme (15%)", "Geschichte (05%)", "Handwerk (05%)", "Horchen (20%)",
        ])
        // Attributes: three columns of three, read in rows.
        let grid = CharacterSheetGrouping.group([
            placed("ST", x: 222, y: 726), placed("GE", x: 302, y: 726), placed("MA", x: 381, y: 726),
            placed("KO", x: 222, y: 694), placed("ER", x: 302, y: 694), placed("BI", x: 381, y: 694),
        ])
        #expect(CharacterSheetOrdering.ordered(grid)[0].pairs.map(\.label) == ["ST", "GE", "MA", "KO", "ER", "BI"])
    }

    @Test("A table's rows keep their order")
    func tableRows() {
        let grouped = CharacterSheetGrouping.group([pair("Dolch", table: "WAFFEN"), pair("Axt", table: "WAFFEN"), pair("Bogen", table: "WAFFEN")])
        #expect(CharacterSheetOrdering.ordered(grouped)[0].pairs.map(\.label) == ["Dolch", "Axt", "Bogen"])
    }

    @Test("With a reference its groups and entries come first, in its order")
    func template() {
        let template = CharacterTemplate(sections: [
            .init(title: "Sphären", entries: [.init(name: "Feuer", kind: .number, supportsDice: false), .init(name: "Wasser", kind: .number, supportsDice: false)]),
        ])
        let grouped = CharacterSheetGrouping.group([pair("VOLK", "Zwerg"), pair("Wasser", "3"), pair("Luft", "1"), pair("Feuer", "4")], template: template)
        let ordered = CharacterSheetOrdering.ordered(grouped, template: template)
        #expect(ordered.map(\.title) == ["Sphären", "Profil"])
        #expect(ordered[0].pairs.map(\.label) == ["Feuer", "Wasser", "Luft"])
    }
}

@Suite("Character sheet links and dice")
@MainActor
struct CharacterSheetLinksAndDiceTests {
    @Test("An entry of a weapons, armor, skills, talents, spells or equipment group links the table of its name")
    func links() async {
        let result = await CharacterSheetImport.result(
            from: [
                pair("KÖRPER", "5"), pair("Flink", "RANG: I", table: "TALENT"), pair("5x Lynzblatt", "", table: "AUSRÜSTUNG"),
                pair("Schlitzohr", "RANG: I", table: "TALENT"),
            ],
            tableLookup: PhaseTableLookup(names: ["Flink", "Lynzblatt", "Körper", "Schlitzohr Extra"])
        )
        let talents = result.sections.first { $0.title == "Talente" }?.entries
        // The link replaces the key, the value stays.
        #expect(talents?[0].name == "[Flink](masterrpg://table/Flink)")
        #expect(talents?[0].value == "RANG: I")
        // Only the exact name links: `Schlitzohr Extra` is another table.
        #expect(talents?[1].name == "Schlitzohr")
        #expect(result.sections.first { $0.title == "Ausrüstung" }?.entries[0].name == "[Lynzblatt](masterrpg://table/Lynzblatt)")
        // An attribute is not looked up, even if a table has its name.
        #expect(result.sections.first { $0.title == "Attribute" }?.entries[0].name == "KÖRPER")
    }

    @Test("The entry of a table is the key: it links with its own spelling, the value and the kind stay")
    func entryLinks() async {
        let talents = UUID()
        let lookup = PhaseTableLookup(entries: [entry("Flink", in: talents, "Talente")])
        let result = await CharacterSheetImport.result(
            from: [pair("FLINK", "3", table: "TALENT"), pair("Zäh", "2", table: "TALENT")],
            tableLookup: lookup
        )
        let entries = result.sections.first { $0.title == "Talente" }?.entries
        #expect(entries?[0].name == "[Flink](masterrpg://table/\(talents)/Flink)")
        #expect(entries?[0].value == "3")
        #expect(entries?[0].kind == .number)
        #expect(entries?[1].name == "Zäh")
    }

    @Test("Several tables with the entries: the reference Character's table wins")
    func referenceTable() async {
        let mine = UUID(), other = UUID()
        let lookup = PhaseTableLookup(entries: [entry("Flink", in: mine, "Talente"), entry("Flink", in: other, "Talente")])
        let template = CharacterTemplate(sections: [
            CharacterTemplate.Section(title: "Talente", entries: [.init(name: "Zäh", kind: .text, supportsDice: false)], tableIds: [mine])
        ])
        let result = await CharacterSheetImport.result(from: [pair("Flink", "I", table: "TALENT")], template: template, tableLookup: lookup, tableChooser: { _ in
            Issue.record("nothing to ask")
            return nil
        })
        #expect(result.sections.first { $0.title == "Talente" }?.entries[0].name.contains("\(mine)") == true)
    }

    @Test("Several tables with the entries: the table with more of them wins, a tag or folder breaks the tie")
    func coverageAndHints() async {
        let group = CharacterSheetGroup(kind: .talents, title: "Talente", pairs: [])
        let big = UUID(), small = UUID()
        let outcome = CharacterSheetTableChoosing.resolve(
            candidates: [.init(id: big, name: "A", hints: [], count: 3), .init(id: small, name: "B", hints: [], count: 1)],
            group: group, referenceTableIds: []
        )
        #expect(outcome == .table(big))

        let plain = UUID(), tagged = UUID()
        let tie = CharacterSheetTableChoosing.resolve(
            candidates: [.init(id: plain, name: "Liste", hints: ["Regeln"], count: 2), .init(id: tagged, name: "Liste", hints: ["Talente"], count: 2)],
            group: group, referenceTableIds: []
        )
        #expect(tie == .table(tagged))
        // English kind words and a short tag: `Art` is too short to count.
        let folder = CharacterSheetTableChoosing.resolve(
            candidates: [.init(id: plain, name: "Liste", hints: ["Art"], count: 2), .init(id: tagged, name: "Liste", hints: ["Talents"], count: 2)],
            group: group, referenceTableIds: []
        )
        #expect(folder == .table(tagged))
    }

    @Test("Equal tables without a hint are asked: the answer links, no answer or no chooser links nothing ambiguous")
    func asks() async {
        let first = UUID(), second = UUID()
        let lookup = PhaseTableLookup(entries: [entry("Flink", in: first, "Liste"), entry("Flink", in: second, "Liste")])
        let pairs = [pair("Flink", "I", table: "TALENT")]
        var asked: [CharacterTableChoice] = []

        let answered = await CharacterSheetImport.result(from: pairs, tableLookup: lookup, tableChooser: { choice in
            asked.append(choice)
            return second
        })
        #expect(asked.count == 1)
        #expect(asked.first?.groupTitle == "Talente")
        #expect(asked.first?.candidates.count == 2)
        #expect(answered.sections.first { $0.title == "Talente" }?.entries[0].name.contains("\(second)") == true)

        let declined = await CharacterSheetImport.result(from: pairs, tableLookup: lookup, tableChooser: { _ in nil })
        #expect(declined.sections.first { $0.title == "Talente" }?.entries[0].name == "Flink")

        let withoutChooser = await CharacterSheetImport.result(from: pairs, tableLookup: lookup)
        #expect(withoutChooser.sections.first { $0.title == "Talente" }?.entries[0].name == "Flink")
    }

    @Test("A name only one table has links without asking, also when the group's table is another")
    func uniqueName() async {
        let talents = UUID(), others = UUID()
        let lookup = PhaseTableLookup(entries: [entry("Flink", in: talents, "Talente"), entry("Zäh", in: talents, "Talente"), entry("Rüstkunde", in: others, "Sonstiges")])
        let result = await CharacterSheetImport.result(
            from: [pair("Flink", "I", table: "TALENT"), pair("Zäh", "I", table: "TALENT"), pair("Rüstkunde", "I", table: "TALENT")],
            tableLookup: lookup, tableChooser: { _ in
                Issue.record("nothing to ask")
                return nil
            }
        )
        let entries = result.sections.first { $0.title == "Talente" }?.entries
        #expect(entries?.allSatisfy { $0.name.hasPrefix("[") } == true)
    }

    @Test("A dice formula in a value gets a dice item, the same formula the same one")
    func dice() async {
        let existing = UUID()
        let result = await CharacterSheetImport.result(
            from: [
                pair("Dolch", "Schaden: 1W6+2", table: "WAFFEN"), pair("Schwert", "Schaden: 1w6+2", table: "WAFFEN"),
                pair("Bogen", "2d10", table: "WAFFEN"), pair("Stab", "W20", table: "WAFFEN"), pair("Keule", "stark", table: "WAFFEN"),
            ],
            diceLookup: PhaseDiceLookup(existing: ["1d20": existing])
        )
        let entries = result.sections[0].entries
        #expect(entries[0].diceId != nil)
        #expect(entries[0].diceId == entries[1].diceId)
        #expect(entries[2].diceId != nil && entries[2].diceId != entries[0].diceId)
        #expect(entries[3].diceId == existing)
        #expect(entries[4].diceId == nil)
        // Only dice the library does not have are pending, once each.
        #expect(Set(result.pendingDice.map(\.text)) == ["1d6+2", "2d10"])
        #expect(result.pendingDice.count == 2)
    }

    @Test("Without lookups there are no links and no dice")
    func withoutLookups() async {
        let result = await CharacterSheetImport.result(from: [pair("Dolch", "1W6", table: "WAFFEN")])
        #expect(result.sections[0].entries[0].value == "1W6")
        #expect(result.sections[0].entries[0].diceId == nil)
        #expect(result.pendingDice.isEmpty)
    }

    @Test("The whole import: profile as the own entries, then the groups in order; repeats are numbered; numbers are numbers")
    func pipeline() async {
        let result = await CharacterSheetImport.result(from: [
            pair("Seil", table: "AUSRÜSTUNG"), pair("KÖRPER", "5"), pair("VOLK", "Zwerg"), pair("GRÖSSE", "1,15"),
            pair("Besonderes", "a"), pair("Besonderes", "b"), pair("Flink", "RANG: I", table: "TALENT"),
        ])
        #expect(result.sections.map(\.title) == ["", "Attribute", "Talente", "Ausrüstung"])
        let profile = result.sections[0].entries
        #expect(profile.map(\.name) == ["VOLK", "GRÖSSE", "Besonderes", "Besonderes 2"])
        #expect(profile[1].kind == .decimal && profile[1].value == "1.15")
        #expect(result.sections[1].entries[0].kind == .number)
    }
}

// MARK: - With and without a reference Character

/// A reference Character only suggests: its words, groups and order come on top of the common
/// ones, nothing the sheet has is dropped for it, and everything also works without one.
@Suite("Character sheet with and without a reference")
@MainActor
struct CharacterSheetReferenceTests {
    private func reference(_ sections: [(String, [String])]) -> CharacterTemplate {
        CharacterTemplate(sections: sections.map { title, names in
            .init(title: title, entries: names.map { .init(name: $0, kind: .text, supportsDice: false) })
        })
    }

    /// A wizard's sheet: profile, attributes, a spell table and equipment.
    private var wizard: [CharacterSheetPair] {
        [
            pair("VOLK", "Elf"), pair("KÖRPER", "5"),
            pair("Feuerball", "ZB: +1", table: "ZAUBER"), pair("Blitz", "ZB: +2", table: "ZAUBER"),
            pair("Stab", "", table: "AUSRÜSTUNG"),
        ]
    }

    // Phase 1: keys

    /// A one-page flat sheet: `Mana` and `12` are printed in the same type, so only a known name
    /// says which one is the label.
    /// Nobody else holds the document: the reader takes it off the main actor.
    private nonisolated func sheet() throws -> sending PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let consumer = try #require(CGDataConsumer(data: data))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        func draw(_ text: String, x: CGFloat, y: CGFloat) {
            let font = CTFontCreateWithName("Helvetica" as CFString, 11, nil)
            let attributed = NSAttributedString(string: text, attributes: [.font: font])
            context.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
        }
        draw("VOLK:", x: 50, y: 780)
        draw("Elf", x: 120, y: 780)
        draw("KLASSE:", x: 50, y: 760)
        draw("Magier", x: 120, y: 760)
        draw("Mana", x: 50, y: 700)
        draw("12", x: 150, y: 700)
        draw("Erfahrung", x: 50, y: 680)
        draw("340", x: 150, y: 680)
        draw("ALTER:", x: 50, y: 660)
        draw("120", x: 120, y: 660)
        draw("GEWICHT:", x: 50, y: 640)
        draw("80", x: 120, y: 640)
        context.endPDFPage()
        context.closePDF()
        return try #require(PDFDocument(data: data as Data))
    }

    @Test("Phase 1 without a reference: the common words and the layout decide")
    func keysWithout() async throws {
        let pairs = try await CharacterSheetGeometryReader.pairs(of: try sheet()).pairs
        let labels = pairs.map(\.label)
        #expect(labels.contains("Volk") && labels.contains("Klasse"))
        #expect(!labels.contains("Mana"))
    }

    @Test("Phase 1 with a reference: its entry names are labels too, and the others stay")
    func keysWith() async throws {
        let pairs = try await CharacterSheetGeometryReader.pairs(of: try sheet(), knownLabels: ["Mana", "Erfahrung"]).pairs
        #expect(pairs.contains { $0.label == "Mana" && $0.value == "12" })
        #expect(pairs.contains { $0.label == "Erfahrung" && $0.value == "340" })
        #expect(pairs.contains { $0.label == "Volk" && $0.value == "Elf" })
    }

    // Phase 2: groups

    @Test("Phase 2 without a reference: the spells are a group of their own")
    func groupsWithout() {
        let grouped = CharacterSheetGrouping.group(wizard)
        #expect(grouped.groups.first { $0.kind == .spells }?.pairs.map(\.label) == ["Feuerball", "Blitz"])
    }

    @Test("Phase 2 with a reference without spells: the spells are still a group, by the common rules")
    func groupsWithReferenceWithoutSpells() {
        let template = reference([("", ["Name"]), ("Sphären", ["Feuer"])])
        let grouped = CharacterSheetGrouping.group(wizard, template: template)
        #expect(grouped.groups.first { $0.kind == .spells }?.pairs.map(\.label) == ["Feuerball", "Blitz"])
        #expect(grouped.groups.first { $0.kind == .equipment } != nil)
        #expect(grouped.groups.first { $0.kind == .attributes } != nil)
    }

    @Test("Phase 2 with a reference that has spells: the sheet's spells go into the reference's group, under its title")
    func groupsWithReferenceWithSpells() {
        let template = reference([("Sprüche", ["Magisches Geschoss"])])
        let grouped = CharacterSheetGrouping.group(wizard, template: template)
        let spells = grouped.groups.filter { $0.kind == .spells }
        #expect(spells.count == 1)
        #expect(spells[0].title == "Sprüche")
        #expect(spells[0].fromReference)
        #expect(spells[0].pairs.map(\.label) == ["Feuerball", "Blitz"])
    }

    @Test("Phase 2: a table row named like a reference entry goes to the reference's group")
    func tableRowByName() {
        let template = reference([("Sphären", ["Feuerball"])])
        let grouped = CharacterSheetGrouping.group(wizard, template: template)
        #expect(grouped.groups.first { $0.title == "Sphären" }?.pairs.map(\.label) == ["Feuerball"])
        #expect(grouped.groups.first { $0.kind == .spells }?.pairs.map(\.label) == ["Blitz"])
    }

    // Phase 3: order

    @Test("Phase 3 without a reference: the groups come in the order of the kinds")
    func orderWithout() {
        let ordered = CharacterSheetOrdering.ordered(CharacterSheetGrouping.group(wizard))
        #expect(ordered.map(\.kind) == [.profile, .attributes, .spells, .equipment])
    }

    @Test("Phase 3 with a reference: its groups come first in its order, the sheet's other groups follow by the common order")
    func orderWith() {
        let template = reference([("Ausrüstung", ["Stab"]), ("Sphären", ["Feuer"])])
        let grouped = CharacterSheetGrouping.group(wizard + [pair("Feuer", "3")], template: template)
        let ordered = CharacterSheetOrdering.ordered(grouped, template: template)
        #expect(ordered.map(\.title) == ["Ausrüstung", "Sphären", "Profil", "Attribute", "Zauber"])
    }

    @Test("The whole import with a reference keeps every group of the sheet")
    func wholeImport() async {
        let template = reference([("Sphären", ["Feuer"])])
        let result = await CharacterSheetImport.result(from: wizard, template: template)
        let titles = result.sections.map(\.title)
        #expect(titles.contains("Zauber") && titles.contains("Ausrüstung") && titles.contains("Attribute"))
        #expect(result.sections.flatMap(\.entries).count == 5)
    }
}

#endif
