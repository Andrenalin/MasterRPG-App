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
}

#endif
