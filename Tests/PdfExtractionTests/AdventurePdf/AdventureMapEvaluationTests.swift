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
