// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// The maps of the fixtures: levels with numbered rooms and a picture next to them. Text layer only (no Vision), so the
/// numbers are those of this reading; the pictures are the ones the scanner puts with a level.
@Suite("Maps of the fixture adventures", .serialized)
struct AdventureMapEvaluationTests {
    private func maps(of fixture: String, document index: Int) async throws -> [AdventureMap] {
        guard let document = try? AdventureGmzFixture.load(named: fixture).document(at: index) else { return [] }
        let text = try await AdventurePdfText.read(document, readsImageText: false)
        let classification = text.classified()
        let pictures = try await AdventurePdfPictures.read(document, text: text, classification: classification) { if case .map = $0 { true } else { false } }
        return AdventureMapReader.maps(in: text, classification: classification, pictures: AdventurePdfPictures.named(pictures, pdfName: fixture))
    }

    @Test("Schrecken des Sternenmeers: the decks and areas with a picture are maps with their rooms")
    func sternenmeer() async throws {
        let maps = try await maps(of: "Schrecken des Sternenmeers", document: 0)
        #expect(maps.count >= 4, "\(maps.map(\.name))")
        for map in maps {
            #expect(map.name.hasPrefix("Schrecken des Sternenmeers – "), "\(map.name)")
            #expect(!map.rooms.isEmpty, "\(map.name) has no rooms")
            #expect(map.picture.pixelWidth >= 120 && map.picture.pixelHeight >= 120)
            #expect(!map.picture.data.isEmpty)
        }
        let caves = try #require(maps.first { $0.name.hasSuffix("– B") || $0.name.hasSuffix("– C") })
        #expect(caves.rooms.count >= 10, "\(caves.name)")
        #expect(caves.rooms.first?.name.hasPrefix("B1") == true || caves.rooms.first?.name.hasPrefix("C1") == true)
    }

    /// The room titles are bold and many wrap over two lines in the narrow columns ("6 Brunnenschacht und Hyänen-" / "zwinger"),
    /// and the first one stands right under the large chapter title: none of them may be left in the text of the room before.
    @Test("Halle von Barcamar: the rooms of every map are numbered from 1 without a gap")
    func barcamar() async throws {
        let maps = try await maps(of: "Halle von Barcamar", document: 1)
        // Orakel, Silberstein, Kohlesenke, the temple (7, 7A, 7B, 7C), Nazammar, the laboratory. The text layer alone puts
        // pictures with Silberstein and the temple too; with Vision on the pages the two have none.
        let numbers = maps.map { map in Set(map.rooms.compactMap { Int($0.name.prefix { $0.isNumber }) }) }
        #expect(maps.count == 6, "\(maps.map(\.name))")
        #expect(numbers == [18, 11, 11, 10, 26, 11].map { Set(1...$0) }, "\(numbers.map { $0.sorted() })")
        let nazammar = try #require(maps.first { $0.rooms.count == 26 })
        #expect(nazammar.rooms[5].name.hasPrefix("6 Brunnenschacht und Hyänenzwinger"), "\(nazammar.rooms[5].name)")
        #expect(!nazammar.rooms[4].content.contains("Brunnenschacht"), "room 5 still holds the title of room 6")
    }

    /// The floors of the tower are pictures with the name of the floor printed on them; the text has no title for the third one.
    /// The labels alone do it, without the model: the maps are named like the floors and come in their order.
    @Test("Der verlassene Magierturm: one map for each floor, named like the label on its picture")
    func magierturm() async throws {
        let name = "Der verlassen Magierturm"
        let (text, classification) = try await AdventureClassificationTests.classified(named: name, pdfIndex: 0)
        let document = try AdventureGmzFixture.load(named: name).document(at: 0)
        let pictures = try await AdventurePdfPictures.read(document, text: text, classification: classification)
        let maps = AdventureMapReader.maps(in: text, classification: classification, pictures: AdventurePdfPictures.named(pictures, pdfName: name))
        #expect(maps.map(\.name) == ["Erdgeschoss", "1. Stock", "2. Stock", "3. Stock", "4. Stock", "5. Stock"], "\(maps.map(\.name))")
        // A drawing of the tower and the portraits of the monsters are no maps.
        #expect(maps.allSatisfy { $0.picture.levelName != nil })
        // The floors have no room keys: the text of a floor is its room, not the description of the Map.
        #expect(maps.allSatisfy { $0.description.isEmpty }, "\(maps.map { $0.description.prefix(40) })")
        #expect(maps.filter { !$0.rooms.isEmpty }.count >= 5, "\(maps.map { $0.rooms.map(\.name) })")
    }

    @Test("Asche der Drachen: the twelve rooms with their picture are one map")
    func asche() async throws {
        let maps = try await maps(of: "Asche der Drachen", document: 0)
        #expect(maps.count == 1)
        #expect(maps.first?.rooms.count ?? 0 >= 10)
        #expect(maps.first?.rooms.first?.name.hasPrefix("1.") == true)
    }

    /// Two pictures side by side on page 2, with the room numbers as text drawn over them; the key starts on page 1
    /// ("1 - Eingang" under "Ebene 1") and runs to page 4 ("20"–"22" after the hoard list of room 19).
    @Test("Die Schrecken der Drachenfeste: Ebene 1 (rooms 1–15) and Ebene 2 (rooms 16–22) are maps")
    func drachenfeste() async throws {
        let maps = try await maps(of: "Die Schrecken der Drachenfeste", document: 0)
        for map in maps {
            print("MAP \(map.name) | page \(map.page) | picture \(map.picture.pixelWidth)x\(map.picture.pixelHeight) | \(map.rooms.count) rooms")
            for room in map.rooms { print("  ROOM p\(room.page) \(room.name) — \(room.content.prefix(100).replacing("\n", with: " "))") }
        }
        #expect(maps.count == 2, "\(maps.map(\.name))")
        let first = try #require(maps.first)
        #expect(first.name.localizedStandardContains("Ebene 1"), "\(first.name)")
        #expect(first.rooms.count == 15, "\(first.rooms.map(\.name))")
        #expect(first.rooms.first?.name.hasPrefix("1") == true)
        let second = try #require(maps.last)
        #expect(second.name.localizedStandardContains("Ebene 2"), "\(second.name)")
        #expect(second.rooms.count == 7, "\(second.rooms.map(\.name))")
        #expect(second.rooms.first?.name.hasPrefix("16") == true)
    }
}

#endif
