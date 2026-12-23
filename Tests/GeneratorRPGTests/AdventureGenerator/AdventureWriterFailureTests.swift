// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// A request that fails is reported, and one that would fail the same way again ends the run.
@Suite("Adventure writer failures")
struct AdventureWriterFailureTests {
    private struct Boom: Error {}

    @Test("Only a failure of one request lets the run go on")
    func classification() {
        #expect(AdventureWriterFailure(Boom()) == .other)
        #expect(!AdventureWriterFailure.other.stopsTheRun)
        #expect(AdventureWriterFailure(AdventureWriterError.unavailable) == .unavailable)
        #expect(AdventureWriterFailure(AdventureWriterFailure.rateLimited) == .rateLimited)
        for failure in [AdventureWriterFailure.rateLimited, .privateCloud, .unsupportedLanguage, .unavailable] {
            #expect(failure.stopsTheRun)
        }
    }

    @Test("A chunk that fails is named and the next one is sent; a stopping failure sends no more")
    func chunks() async throws {
        var sent: [[Int]] = []
        var failed: [Int] = []
        try await AdventureRoomChunks.write([1, 2, 3, 4, 5], perRequest: 2, writer: "test") { chunk in
            sent.append(chunk)
            if chunk.first == 3 { throw Boom() }
        } failed: { chunk in
            failed += chunk
        }
        #expect(sent == [[1, 2], [3, 4], [5]])
        #expect(failed == [3, 4])

        sent = []
        await #expect(throws: AdventureWriterFailure.rateLimited) {
            try await AdventureRoomChunks.write([1, 2, 3, 4, 5], perRequest: 2, writer: "test") { chunk in
                sent.append(chunk)
                throw AdventureWriterFailure.rateLimited
            } failed: { _ in }
        }
        #expect(sent == [[1, 2]])
    }

    @Test("A creature of the list is found by its name, written new or bare")
    func creaturesByName() {
        let id = UUID()
        let candidates = [CreatureCandidate(id: id, name: "Goblin", kind: "monster", tags: [], summary: "")]
        let answer = """
        Room 1
        Creatures: +goblin x2
        Loot: none
        Needed: none
        Room 2
        Creatures: Goblin x3; a shadow that is nowhere in the list
        """

        let result = AdventureEncounterWriter.parse(answer, wanted: [1, 2], candidates: candidates)

        #expect(result.rooms[1]?.creatures == [.init(source: .library(id), count: 2)])
        #expect(result.rooms[2]?.creatures == [.init(source: .library(id), count: 3)])
        #expect(result.newCreatures.isEmpty)
    }
}

#endif
