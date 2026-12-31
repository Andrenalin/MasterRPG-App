// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import RPGResourcesDebug
import Testing

@testable import GeneratorRPG

/// The creatures and persons of the fixtures: the adventure reader must find their stat blocks and read them into Characters,
/// and no table may be made of them. The expectations were written from the rendered pages.
@Suite("Adventure stat blocks of the fixtures", .serialized)
struct AdventureStatBlockEvaluationTests {
    private static let ruleBook = LoadedCharacters {
        ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf").flatMap { PDFDocument(url: $0) }
    }

    private static let barcamar = LoadedCharacters {
        (try? AdventureGmzFixture.load(named: "Halle von Barcamar")).flatMap { try? $0.document(at: 1) }
    }

    private static let sternenmeer = LoadedCharacters {
        (try? AdventureGmzFixture.load(named: "Schrecken des Sternenmeers")).flatMap { try? $0.document(at: 0) }
    }

    /// Reads a PDF once for all tests of a book.
    private final class LoadedCharacters: @unchecked Sendable {
        private var characters: [AdventureCharacter]?
        private let lock = NSLock()
        private let open: @Sendable () -> PDFDocument?

        init(open: @escaping @Sendable () -> PDFDocument?) {
            self.open = open
        }

        func characters() async throws -> [AdventureCharacter] {
            if let cached = lock.withLock({ characters }) { return cached }
            guard let document = open() else { return [] }
            let text = try await AdventurePdfText.read(document, readsImageText: false)
            let result = AdventureStatBlockReader.characters(in: text, classification: text.classified())
            lock.withLock { characters = result }
            return result
        }
    }

    private func character(_ name: String, in book: LoadedCharacters) async throws -> AdventureCharacter {
        let all = try await book.characters()
        let match = all.first { $0.name == name }
        return try #require(match, "No \(name) in \(all.compactMap(\.name))")
    }

    private func values(of character: AdventureCharacter) -> [String: String] {
        Dictionary(character.result.sections.flatMap(\.entries).map { ($0.name, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Dungeonslayers 4

    @Test("The bestiary of the rule book gives more than seventy Characters, almost all with the nine attributes")
    func ruleBookCount() async throws {
        let all = try await Self.ruleBook.characters()
        #expect(all.count >= 70, "\(all.count) stat blocks")
        let attributes = ["KÖR", "AGI", "GEI", "ST", "BE", "VE", "HÄ", "GE", "AU"]
        let complete = all.filter { Set(attributes).isSubset(of: values(of: $0).keys) }
        #expect(complete.count * 100 >= all.count * 90, "\(complete.count) of \(all.count) have all attributes")
    }

    @Test("Monsters of the rule book are Characters with their values", arguments: [
        ("Goblin", ["KÖR": "5", "AGI": "7", "GEI": "3", "ST": "2", "BE": "2", "VE": "1", "HÄ": "1", "GE": "2", "AU": "0", "EP": "42"]),
        ("Oger", ["KÖR": "12", "AGI": "4", "GEI": "2", "ST": "3", "BE": "2", "VE": "1", "HÄ": "3", "GE": "0", "AU": "0"]),
        ("Drachenwelpe", ["KÖR": "9", "AGI": "11", "GEI": "5", "ST": "2", "BE": "3", "VE": "1"]),
    ])
    func ruleBookMonster(name: String, expected: [String: String]) async throws {
        let monster = try await character(name, in: Self.ruleBook)
        let found = values(of: monster)
        for (label, value) in expected { #expect(found[label] == value, "\(name) \(label)") }
    }

    @Test("The values on the icons of the rule book are read by their place", arguments: [
        ("Basilisk", ["Lebenskraft": "168", "Abwehr": "20", "Initiative": "10", "Laufen": "7", "Schlagen": "19"]),
        ("Baumherr", ["Lebenskraft": "70", "Abwehr": "27", "Initiative": "1", "Laufen": "3.5", "Schlagen": "27"]),
    ])
    func ruleBookIconValues(name: String, expected: [String: String]) async throws {
        let monster = try await character(name, in: Self.ruleBook)
        let found = values(of: monster)
        for (label, value) in expected { #expect(found[label] == value, "\(name) \(label)") }
        // Their ranged attack icon is pale.
        #expect(found["Schießen"] == nil)
    }

    @Test("Almost every stat block of the rule book has the values of its icons")
    func ruleBookIconCount() async throws {
        let all = try await Self.ruleBook.characters()
        let complete = all.filter { Set(["Lebenskraft", "Abwehr", "Initiative", "Laufen"]).isSubset(of: values(of: $0).keys) }
        let missing = all.filter { values(of: $0)["Lebenskraft"] == nil }.compactMap(\.name)
        #expect(complete.count * 100 >= all.count * 90, "\(complete.count) of \(all.count); without: \(missing)")
    }

    @Test("The named creatures of the bestiary are all there", arguments: [
        "Goblin", "Hobgoblin", "Kobold", "Oger", "Ork", "Skelett", "Zombie", "Wolf", "Unwolf", "Jungdrache", "Todesfee", "Schatten", "Gargyl", "Mumie"
    ])
    func ruleBookNames(name: String) async throws {
        let all = try await Self.ruleBook.characters()
        #expect(all.contains { $0.name == name }, "\(name) is not in \(all.compactMap(\.name))")
    }

    @Test("The names of the Characters are names: no chapter, no values")
    func ruleBookNamesAreClean() async throws {
        let names = try await Self.ruleBook.characters().compactMap(\.name)
        try #require(names.count >= 70, "\(names.count) names")
        for name in names {
            #expect(!name.contains("Bestiarium"), "\(name)")
            #expect(!name.contains("KÖR"), "\(name)")
            #expect(name.first(where: \.isLetter) != nil && !(name.first?.isNumber ?? false) || name.hasPrefix("4."), "\(name)")
        }
    }

    // MARK: - Adventures

    @Test("Halle von Barcamar: the people of the Karta and the gnolls are Characters")
    func barcamar() async throws {
        let all = try await Self.barcamar.characters()
        #expect(all.count >= 25)
        let warrior = try await character("Krieger der Karta (KRI 2)", in: Self.barcamar)
        #expect(values(of: warrior)["KÖR"] == "8")
        #expect(values(of: warrior)["EP"] == "78")
        let gnoll = try await character("Gnollkrieger", in: Self.barcamar)
        #expect(values(of: gnoll)["AGI"] == "7")
    }

    @Test("Schrecken des Sternenmeers: the captains and pirates are Characters")
    func sternenmeer() async throws {
        let all = try await Self.sternenmeer.characters()
        #expect(all.count >= 14)
        let balthus = try await character("Balthus Eichblatt", in: Self.sternenmeer)
        #expect(values(of: balthus)["GEI"] == "8")
        #expect(values(of: balthus)["Talente"]?.contains("Nekromantie") == true)
        #expect(all.contains { $0.name == "Kapitän Braniu" })
    }

    // MARK: - No tables

    @Test("The table reader makes no table of the bestiary: creatures are Characters")
    func bestiaryIsNoTable() async throws {
        let url = try #require(ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf"))
        let document = try #require(PDFDocument(url: url))
        // Page 114 is the end of the magic items (two tables); the bestiary starts on page 115.
        // The page before shows that the reader does read tables here.
        let before = try await TablePdfImport.readAll(document, pages: 114...114, readsImageText: false)
        try #require(!before.lists.isEmpty || !before.dice.isEmpty, "No table on page 114")
        let tables = try await TablePdfImport.readAll(document, pages: 115...135, readsImageText: false)
        // Page 115 also prints a real table: what turns a creature into a heroic or an epic one.
        #expect(tables.lists.map(\.name) == ["Gegner"], "Lists on the bestiary pages: \(tables.lists.map { "\($0.name) p\($0.page)" })")
        #expect(tables.dice.isEmpty, "Tables on the bestiary pages: \(tables.dice.map { "\($0.name) p\($0.page)" })")
    }

    @Test("No list or table of the whole rule book holds a stat block")
    func noStatBlockInTables() async throws {
        let url = try #require(ResourcesDebug.tablePdfFixtureUrl(named: "Dungeonslayers 4", extension: "pdf"))
        let document = try #require(PDFDocument(url: url))
        let tables = try await TablePdfImport.readAll(document, readsImageText: false)
        try #require(!tables.lists.isEmpty)
        try #require(!tables.dice.isEmpty)
        for list in tables.lists {
            #expect(!TablePdfListValidator.isStatBlockList(list.entries), "\(list.name) p\(list.page)")
            #expect(!list.entries.contains { AdventureStatBlockRules.labels(in: $0.content).count >= AdventureStatBlockRules.minimumLabels }, "\(list.name) p\(list.page)")
        }
        for table in tables.dice {
            #expect(!table.rows.contains { AdventureStatBlockRules.labels(in: $0.content).count >= AdventureStatBlockRules.minimumLabels }, "\(table.name) p\(table.page)")
        }
    }
}

#endif
