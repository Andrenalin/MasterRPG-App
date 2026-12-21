// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// Runs the real writers once and prints what the model answered and what was read from it. Only on request:
/// `TEST_RUNNER_ADVENTURE_WRITER_PROBE=1` (and `_MODEL=cloud` for Private Cloud Compute).
@Suite("Adventure writer probe", .enabled(if: ProcessInfo.processInfo.environment["ADVENTURE_WRITER_PROBE"] == "1"))
struct AdventureWriterProbeTests {
    private var model: AdventureWriterModel {
        ProcessInfo.processInfo.environment["ADVENTURE_WRITER_PROBE_MODEL"] == "cloud" ? .privateCloud : .onDevice
    }

    @Test("Encounters for a crypt")
    func encounters() async throws {
        let candidates = ["Skeleton", "Zombie", "Cult Acolyte", "Giant Rat", "Wolf", "Goblin", "Ghoul"].map {
            CreatureCandidate(id: UUID(), name: $0, kind: "monster", summary: "A creature.")
        }
        let rooms = [
            AdventureEncounterRequest.Room(number: 1, kind: "entry stairs", name: "Stairs", isPassage: true),
            AdventureEncounterRequest.Room(number: 2, kind: "ossuary", name: "Bone Hall"),
            AdventureEncounterRequest.Room(number: 3, kind: "burial chamber", name: "Burial Chamber"),
            AdventureEncounterRequest.Room(number: 4, kind: "vault", name: "Sealed Vault")
        ]
        let request = AdventureEncounterRequest(
            adventureTitle: "The Hollow Bell", hook: "A priest vanished.", type: "mystery investigation", tone: "grim",
            danger: "moderate", locationName: "The Sunless Vault", place: "crypt", locationSummary: "The dead are restless.",
            foes: "undead, cultists", clue: "a rusted bell clapper", rooms: rooms, candidates: candidates, language: "English", model: model
        )
        let answer = try await model.respond(
            instructions: AdventureEncounterWriter.instructions(request),
            prompt: AdventureEncounterWriter.prompt(request, chunk: rooms, candidates: candidates)
        )
        print("ENCOUNTER ANSWER:\n\(answer)")
        let parsed = AdventureEncounterWriter.parse(answer, wanted: Set(rooms.map(\.number)), candidates: candidates)
        print("PARSED: \(parsed)")
        #expect(!parsed.rooms.isEmpty)
    }
}

#endif
