// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
@testable import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GeneratorRPG
import MapRPG
import PDFKit
import PdfRPG
import RPGResourcesDebug
import TableRPG

/// The whole runs of "New Adventure from PDF" and "New Monsters & NPCs from PDF" on the real PDF fixtures: the readers
/// (with Vision) and the save into the modules.
@MainActor
@Suite("PDF import runs on the fixtures")
struct PdfImportRunTests {
    /// What `PdfRootModel.adventureContent` hands over for the rule book: its text and the tables of all its pages.
    nonisolated static func ruleBookContent() async throws -> PdfAdventureContent {
        let url = try #require(ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf"))
        let document = try #require(PDFDocument(url: url))
        let text = try await AdventurePdfText.read(document, readsImageText: false)
        let found = try await TablePdfImport.readAll(document, pageNumbers: Set(1...document.pageCount), adventureText: text, readsImageText: false)
        return PdfAdventureContent(name: "Dungeonslayers 4", text: text, tables: PdfTableContent(name: "Dungeonslayers 4", tables: found.dice, lists: found.lists))
    }

    /// Imports the PDF of an `AbenteuerPDFextractor` export as a PDF item and returns its id.
    static func importPdfItem(named name: String, into root: AdventureRootModel) async throws -> UUID {
        let url = try #require(ResourcesDebug.adventurePdfFixtureUrl(named: name))
        let pdfsBefore = Set(root.pdfRoot.itemControllable.itemDataModel.items)
        _ = try await root.pdfRoot.importControllable.importUrl(from: url).value
        let pdfController = root.pdfRoot.itemControllable
        return try #require(pdfController.itemDataModel.items.first { !pdfsBefore.contains($0) && pdfController.itemSync(for: $0)?.category != .folder })
    }

    /// The whole adventure run on the bestiary of the rule book (pages 114-135): the text reader, the table reader and the save,
    /// as `PdfRootModel.adventureContent` and `importAdventure` do them. The monsters are Characters, not Tables.
    @Test("The adventure run on the rule book creates the monsters as Characters and makes no Table of them")
    func ruleBookMonsters() async throws {
        let content = try await Self.ruleBookContent()
        let root = try await MockRoot.importTestData()
        let charactersBefore = Set(root.characterRoot.itemControllable.itemDataModel.items)
        let tablesBefore = Set(root.tableRoot.itemControllable.itemDataModel.items)

        let id = await root.importAdventure(content).adventureId

        let characterController = root.characterRoot.itemControllable
        let created = characterController.itemDataModel.items.filter { !charactersBefore.contains($0) }.compactMap { characterController.itemSync(for: $0) as? ValueModel }
        let monsters = created.filter { $0.category != .folder }
        #expect(monsters.count >= 70, "\(monsters.count) Characters")
        let goblin = try #require(monsters.first { $0.name == "Goblin" })
        let values = Dictionary(goblin.entries.map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first })
        #expect(values["KÖR"] == "5")
        #expect(values["EP"] == "42")
        // They are in one folder named like the PDF.
        let folder = try #require(created.first { $0.category == .folder })
        #expect(folder.name == "Dungeonslayers 4")
        #expect(goblin.parentId == folder.id)

        // No Table holds a stat block.
        let tableController = root.tableRoot.itemControllable
        let tables = tableController.itemDataModel.items.filter { !tablesBefore.contains($0) }.compactMap { tableController.itemSync(for: $0) as? TableModel }
        for table in tables {
            #expect(!table.entries.contains { ($0.content + " " + $0.name).contains("KÖR:") }, "\(table.name) holds a stat block")
        }

        // The Adventure has an entry named like the Goblin whose content is the link to its Character, no stat block.
        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        let link = LinkBuilder.markdown(name: "Goblin", module: .value, itemId: goblin.id)
        let entry = try #require(saved.entries.first { $0.content.contains(link) })
        #expect(entry.name == "Goblin")
        #expect(entry.content.hasPrefix(link))
        #expect(!entry.content.contains("KÖR:"))
    }

    /// "New Adventure from PDF" reads the tables of the whole PDF, so it gets the Tables "New Table from PDF" gets (it was
    /// only the pages of table-labelled sections: 1 Table of 5 on Barcamar, and a lone Table makes no folder).
    @Test("The adventure run on Halle von Barcamar makes the Tables of New Table from PDF, in a folder")
    func barcamarTables() async throws {
        let fixture = try AdventureGmzFixture.load(named: "Halle von Barcamar")
        let document = try fixture.document(at: 1)
        let specialist = try await TablePdfImport.readAll(document, readsImageText: false)
        let text = try await AdventurePdfText.read(document, readsImageText: false)
        let adventure = try await TablePdfImport.readAll(document, pageNumbers: Set(1...document.pageCount), adventureText: text, readsImageText: false)

        #expect(specialist.dice.count + specialist.lists.count > 1)
        #expect(adventure.dice.map(\.name) == specialist.dice.map(\.name))
        #expect(adventure.lists.map(\.name) == specialist.lists.map(\.name))
        #expect(adventure.dice.contains { $0.name == "Zufallsbegegnungen" })
    }

    /// "New Adventure from PDF" hands over the maps and the creatures of the same readers as "New Map from PDF" and "New
    /// Monsters & NPCs from PDF", so a PDF gives the same ones in both: the names, the rooms, the values, the portraits.
    @Test("The adventure run gives the same maps and creatures as the Map and the Monsters & NPCs imports", arguments: [
        "Die Schrecken der Drachenfeste", "Der Turm des Sturmrufer", "Asche der Drachen"
    ])
    func sameMapsAndCreatures(fixture: String) async throws {
        let root = try await MockRoot.importTestData()
        let pdfId = try await Self.importPdfItem(named: fixture, into: root)

        let adventure = try await root.pdfRoot.adventureContent(for: pdfId)
        let maps = try await root.pdfRoot.mapContent(for: pdfId)
        let creatures = try await root.pdfRoot.creatureContent(for: pdfId)

        #expect(adventure.maps.maps.map(\.name) == maps.maps.map(\.name))
        #expect(adventure.maps.maps.map { $0.rooms.map(\.name) } == maps.maps.map { $0.rooms.map(\.name) })
        #expect(adventure.maps.maps.map(\.picture.data) == maps.maps.map(\.picture.data))
        #expect(adventure.creatures.creatures.map(\.name) == creatures.creatures.map(\.name))
        #expect(adventure.creatures.creatures.map(\.description) == creatures.creatures.map(\.description))
        // The ids of sections, entries and dice are made anew on each read; the values are what must agree.
        func values(_ list: [AdventureCharacter]) -> [[String]] {
            list.map { creature in
                creature.result.sections.flatMap { section in
                    [section.title] + section.entries.map { "\($0.name)=\($0.value) \($0.kind)" }
                } + creature.result.pendingDice.map(\.text)
            }
        }
        #expect(values(adventure.creatures.creatures) == values(creatures.creatures))
        #expect(!adventure.creatures.creatures.isEmpty || !adventure.maps.maps.isEmpty, "\(fixture) gives neither a creature nor a map")
        #expect(
            adventure.creatures.creatures.map { adventure.creatures.portraits[$0.segmentIndex]?.data }
                == creatures.creatures.map { creatures.portraits[$0.segmentIndex]?.data }
        )
    }

    /// The whole run from the PDF item, as "New Adventure from PDF" does it: the PDF of the Drachenfeste export is imported
    /// as a PDF item, read by `PdfRootModel.adventureContent` (with Vision) and saved. Its two levels become Maps with
    /// their rooms, and the Adventure links to the Maps and to each room on them.
    @Test("The adventure run on the Drachenfeste makes its two levels Maps and links the Maps and their rooms")
    func drachenfesteMaps() async throws {
        let root = try await MockRoot.importTestData()
        let pdfId = try await Self.importPdfItem(named: "Die Schrecken der Drachenfeste", into: root)
        let mapsBefore = Set(root.mapRoot.itemControllable.itemDataModel.items)

        let language = await root.pdfImportSteps.language(pdfId)
        let content = try await root.pdfImportSteps.read(pdfId, language) { _ in }
        let id = await root.importAdventure(content).adventureId

        let mapController = root.mapRoot.itemControllable
        let maps = mapController.itemDataModel.items.filter { !mapsBefore.contains($0) }
            .compactMap { mapController.itemSync(for: $0) as? MapModel }
            .filter { $0.category != .folder }
        let roomCounts = maps.map { $0.entries.filter { !$0.isHexGrid }.count }
        #expect(roomCounts.sorted() == [7, 15], "\(maps.map(\.name)) \(roomCounts)")
        let saved = try #require(root.itemController.itemSync(for: id, noGame: true))
        // A level is one entry named like its Map, whose content is the link; the rooms are on the Map only.
        for map in maps {
            let link = LinkBuilder.markdown(name: map.name, module: .map, itemId: map.id)
            let levelEntries = saved.entries.filter { $0.content.contains(link) }
            #expect(levelEntries.count == 1, "\(map.name) is linked from \(levelEntries.count) entries")
            // Its own entry, unless the entry before it names the Map and carries the link.
            if levelEntries.first?.name == map.name { #expect(levelEntries.first?.content.hasPrefix(link) == true) }
            for room in map.entries where !room.isHexGrid {
                #expect(!saved.entries.contains { $0.name == room.name }, "the room \(room.name) is still an entry")
            }
        }
    }

    /// The whole run from the PDF item, as "New Monsters & NPCs from PDF" does it: the PDF of the Sturmrufer export is
    /// imported as a PDF item, read by `PdfRootModel.creatureContent` (with Vision) and saved.
    @Test("The Sturmrufer PDF gives its Luftelementardiener and Drachenwelpe as Characters with values")
    func sturmrufer() async throws {
        let adventureRoot = try await MockRoot.importTestData()
        let pdfId = try await Self.importPdfItem(named: "Der Turm des Sturmrufer", into: adventureRoot)
        let root = adventureRoot.characterRoot

        let content = try await root.creaturePdfImportSteps.read(pdfId) { _ in }
        let outcome = try #require(await root.saveImportedCreatures(content))

        let characters = outcome.creatures.compactMap { root.itemController.itemSync(for: $0.id) }
        let names = characters.map(\.name)
        #expect((2...3).contains(characters.count), "\(names)")
        #expect(names.contains { $0.localizedStandardContains("Luftelementardiener") }, "\(names)")
        #expect(names.contains { $0.localizedStandardContains("Drachenwelpe") }, "\(names)")
        for character in characters {
            #expect(character.entries.contains { $0.name.localizedStandardContains("KÖR") }, "\(character.name) has no KÖR")
            #expect(character.parentId == outcome.folderId)
        }
    }
}

#endif
