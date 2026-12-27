// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Writer of a map's places")
struct MapPlaceWriterTests {
    @Test("The title, the summary and one line for each number asked for are read")
    func parses() {
        let answer = """
        **Title:** Oakford
        Summary: A village by the river.
        1 | The Lucky Devil | Grim Stonethrower | dwarf | Good dwarven beer and a rumor about the mill.
        2 | the glowing anvil | - | none | Horseshoes and blades.
        3 | Not Asked | Someone | human | Nothing.
        1 | A Second Devil | Else | elf | Ignored.
        """
        let result = MapPlaceWriter.parse(answer, wanted: [1, 2])
        #expect(result.title == "Oakford")
        #expect(result.summary == "A village by the river.")
        #expect(result.spots.keys.sorted() == [1, 2])
        #expect(result.spots[1] == MapPlaceWriterResult.Spot(
            name: "The Lucky Devil", host: "Grim Stonethrower", people: "dwarf", text: "Good dwarven beer and a rumor about the mill."
        ))
        #expect(result.spots[2] == MapPlaceWriterResult.Spot(name: "The glowing anvil", text: "Horseshoes and blades."))
    }

    @Test("A number written with the brackets of the layout is read")
    func parsesBracketedNumbers() {
        let answer = """
        <6> | The Gilded Chasm | Elara Duskveil | pilgrims | A sacred rift where light sings.
        <7> | The Mawfen Den | - | - | A hollow where shadows grow teeth.
        """
        let result = MapPlaceWriter.parse(answer, wanted: [6, 7])
        #expect(result.spots.keys.sorted() == [6, 7])
        #expect(result.spots[7]?.host == "")
    }

    @Test("The prompt names the kinds, the time, the idea as untrusted text and the names already used")
    func prompts() {
        let request = MapPlaceWriterRequest(
            place: "village", setting: "medieval fantasy", idea: "Smugglers run it", name: "", language: "German",
            spots: [MapPlaceWriterRequest.Spot(number: 1, kind: "tavern")], model: .onDevice
        )
        let prompt = MapPlaceWriter.prompt(request, describing: request.spots, namesPlace: true, taken: ["Oakford"])
        #expect(prompt.contains("1: tavern"))
        #expect(prompt.contains("medieval fantasy"))
        #expect(prompt.contains("Smugglers run it"))
        #expect(prompt.contains("Title:"))
        #expect(prompt.contains("Oakford"))
        #expect(MapPlaceWriter.instructions(request).contains("German"))
    }
}

#endif
