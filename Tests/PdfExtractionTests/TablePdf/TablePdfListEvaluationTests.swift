// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import RPGResourcesDebug
import Testing

@testable import GeneratorRPG

/// The lists of the rule book "Dungeonslayers 4": the equipment tables (pages 88-90, drawn as ruled grids), the potions
/// (page 96, bold names) and the catalogues of talents and spells (headings). The expectations were written from the
/// rendered pages and the hand-made reference `TablesRefrences.gmz`.
@Suite("Table PDF lists, Dungeonslayers 4", .serialized)
struct TablePdfListEvaluationTests {
    private static let equipment = LoadedLists(pages: 88...90, readsImageText: true)
    private static let treasure = LoadedLists(pages: 105...110, readsImageText: false)
    private static let catalogues = LoadedLists(pages: 27...90, readsImageText: false)

    private final class LoadedLists: @unchecked Sendable {
        private var lists: [PdfExtractedList]?
        private let lock = NSLock()
        private let pages: ClosedRange<Int>
        private let readsImageText: Bool

        init(pages: ClosedRange<Int>, readsImageText: Bool) {
            self.pages = pages
            self.readsImageText = readsImageText
        }

        func lists() async throws -> [PdfExtractedList] {
            if let cached = lock.withLock({ lists }) { return cached }
            guard let url = ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf"),
                  let document = PDFDocument(url: url) else { return [] }
            let result = try await TablePdfImport.readAll(document, pages: pages, readsImageText: readsImageText).lists
            lock.withLock { lists = result }
            return result
        }
    }

    private func list(_ name: String, in source: LoadedLists) async throws -> PdfExtractedList {
        let lists = try await source.lists()
        return try #require(lists.first { $0.name == name }, "No list \(name) in \(lists.map(\.name))")
    }

    @Test("The equipment pages give the price lists, each with its rows")
    func equipmentLists() async throws {
        let lists = try await Self.equipment.lists()
        for (name, count) in [("Beleuchtung", 8), ("Diverses", 6), ("Tiere", 10), ("Im Tempel", 7), ("Reittiere", 7), ("Schlösser", 5), ("Rüstungen", 12), ("Waffen", 28)] {
            let list = try #require(lists.first { $0.name == name }, "No list \(name) in \(lists.map(\.name))")
            #expect(list.entries.count == count, "\(name)")
            #expect(list.entries.allSatisfy { !$0.name.isEmpty }, "\(name)")
        }
    }

    @Test("Armour and weapons keep the value of each column with its header")
    func armourAndWeapons() async throws {
        let armour = try await list("Rüstungen", in: Self.equipment)
        #expect(armour.entries.first == PdfListEntry(name: "Kettenpanzer", content: "PA: +2, Besonderes: Laufen -0,5m, K, Preis: 10GM"))
        #expect(armour.note.contains("Arm- und Beinschienen"))
        let weapons = try await list("Waffen", in: Self.equipment)
        let axe = try #require(weapons.entries.first { $0.name == "Axt" })
        #expect(axe.content == "WB: +1, D, Preis: 6GM")
        let flail = try #require(weapons.entries.first { $0.name == "Zwergenaxt (2h)" })
        #expect(flail.content.contains("Gegnerabwehr -2"))
    }

    @Test("A row the text layer lost is read from the picture of the page")
    func lostRows() async throws {
        let animals = try await list("Tiere", in: Self.equipment)
        // "Schwein" and "Singvogel (mit Käfig)" are missing from the text layer of the PDF.
        #expect(animals.entries.map(\.name).contains { $0.localizedStandardContains("Schwein") })
        #expect(animals.entries.map(\.name).contains { $0.localizedStandardContains("Singvogel") })
    }

    @Test("The potions are one list with the price in front of each text")
    func potions() async throws {
        let potions = try await list("Liste Magischer Tränke", in: Self.treasure)
        #expect(potions.entries.count >= 35)
        let heal = try #require(potions.entries.first { $0.name == "Heiltrank" })
        #expect(heal.content.hasPrefix("(10GM)"))
        #expect(heal.content.contains("W20 Lebenskraft"))
    }

    @Test("The magic weapons and armour of the examples are lists of names with their text")
    func magicItems() async throws {
        let lists = try await Self.treasure.lists()
        let armour = try #require(lists.first { $0.name.localizedStandardContains("Rüstungen") })
        #expect(armour.entries.count >= 18)
        #expect(armour.entries.contains { $0.name == "Bärenpanzer" && $0.content.contains("Raserei") })
        #expect(lists.contains { $0.name.localizedStandardContains("Waffen") && $0.entries.count >= 8 })
    }

    /// The rooms of "Halle von Barcamar" are numbered and named, and their names are set in bold like the entries of a list:
    /// the adventure reader labels them as the key of a map, and a map is not a table.
    @Test("The key of a map is no list")
    func mapIsNoList() async throws {
        let fixture = try AdventureGmzFixture.load(named: "Halle von Barcamar")
        let document = try fixture.document(at: 1)
        let lists = try await TablePdfImport.readAll(document, readsImageText: false).lists
        #expect(!lists.contains { $0.name == "Impressum" }, "The credits belong to the adventure")
        for list in lists {
            let rooms = list.entries.filter { $0.name.first?.isNumber == true }
            #expect(rooms.count < 3, "\(list.name) on page \(list.page) holds rooms: \(rooms.map(\.name))")
        }
    }

    /// The table of the random encounters starts at the bottom of page 19 (rolls 1-7) and goes on over the page (8-20) with
    /// its heading again. A paragraph over the table ends in "… wird mit einem W20 gewürfelt." and is no title.
    @Test("A dice table that goes over a page is one table with a clean name")
    func tableOverPages() async throws {
        let fixture = try AdventureGmzFixture.load(named: "Halle von Barcamar")
        let document = try fixture.document(at: 1)
        let tables = try await TablePdfImport.read(document, pages: 18...21, readsImageText: false)
        let encounters = try #require(tables.first { $0.name == "Zufallsbegegnungen" }, "No table in \(tables.map(\.name))")
        #expect(encounters.die == "W20")
        #expect(encounters.rows.count == 20)
        #expect(encounters.isClean)
        #expect(encounters.rows.first?.content.hasPrefix("Gnollüberfall") == true)
        #expect(encounters.rows.last?.content.hasPrefix("Zwergenkarawane") == true)
    }

    @Test("A spell with a name that sounds like a level (Ebenentor) stays in the list of spells")
    func levelSoundingName() async throws {
        let spells = try await list("Liste der Zaubersprüche", in: Self.catalogues)
        #expect(spells.entries.contains { $0.name == "Ebenentor" })
    }

    // Page 60: white, grey and black circles beside each spell say which class learns it at which level.
    @Test("A spell starts with the levels of the circles beside its name", arguments: [
        (name: "Allheilung", marks: "Weiß 10"),
        (name: "Arkanes Schwert", marks: "Grau 10, Schwarz 8"),
        (name: "Balancieren", marks: "Weiß 2, Grau 3, Schwarz 6"),
        (name: "Bannen", marks: "Weiß 8, Grau 18, Schwarz 14")
    ])
    func spellMarks(name: String, marks: String) async throws {
        let spells = try await list("Liste der Zaubersprüche", in: Self.catalogues)
        let spell = try #require(spells.entries.first { $0.name == name })
        #expect(spell.content.hasPrefix(marks + "\nPreis:"), "\(spell.content.prefix(60))")
    }

    @Test("The talents and the spells are catalogues of more than a hundred entries")
    func catalogues() async throws {
        let lists = try await Self.catalogues.lists()
        let talents = try #require(lists.first { $0.name == "Talentbeschreibungen" })
        #expect(talents.entries.count >= 120)
        let first = try #require(talents.entries.first)
        #expect(first.name == "Abklingen")
        #expect(first.content.contains("Zauberabklingzeit"))
        let spells = try #require(lists.first { $0.name == "Liste der Zaubersprüche" })
        #expect(spells.entries.count >= 125)
        #expect(spells.entries.first?.name == "Allheilung")
        #expect(spells.entries.contains { $0.name == "Feuerball" })
    }
}

#endif
