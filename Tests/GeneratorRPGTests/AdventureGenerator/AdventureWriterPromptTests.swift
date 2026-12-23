// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Testing

@testable import GeneratorRPG

/// The writers' answers are read by their labels: a translated label parses to nothing.
@Suite("Adventure writer prompts")
struct AdventureWriterPromptTests {
    @Test("The outline is asked for in the chosen language with English labels")
    func outlineLabels() {
        let request = AdventureOutlineRequest(
            type: "mystery", tone: "eerie", danger: "dangerous", locationCount: 2, startPlace: "tavern with an inn",
            places: [AdventurePlaceChoice(name: "crypt", blurb: "old graves")], idea: "", language: "German", model: .onDevice
        )

        let instructions = AdventureOutlineWriter.instructions(request)

        #expect(instructions.contains("Write in German"))
        #expect(instructions.contains("Keep the labels"))
        #expect(instructions.contains("in English"))
    }

    @Test("The encounters are asked for in the chosen language with English labels and kinds")
    func encounterLabels() {
        let request = AdventureEncounterRequest(
            adventureTitle: "A", hook: "B", type: "t", tone: "t", danger: "d", locationName: "L", place: "crypt",
            locationSummary: "S", foes: "", clue: "", rooms: [], candidates: [], language: "German", model: .onDevice
        )

        let instructions = AdventureEncounterWriter.instructions(request)
        let prompt = AdventureEncounterWriter.prompt(request, chunk: [], candidates: [])

        #expect(instructions.contains("Keep the labels of the lines (Room, Creatures, Loot, Needed, New) in English."))
        #expect(prompt.contains("Keep the words monster, animal, person, foe, minor, notable and key in English."))
    }
}
#endif
