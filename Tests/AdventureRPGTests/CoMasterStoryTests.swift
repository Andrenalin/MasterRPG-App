// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import GeneratorRPG
@testable import MapRPG

/// Co-Master game: the story read from the entries of a generated Adventure.
@Suite("Co-Master story")
struct CoMasterStoryTests {
    private func location(_ name: String, floors: Int, rooms: Int = 2) -> (AdventureGeneratedLocation, [UUID]) {
        let mapIds = (0..<floors).map { _ in UUID() }
        let roomModels = (1...rooms).map { MapPlaceRoom(id: UUID(), number: $0, kind: "hall", name: "Room \($0)", isPassage: false, story: 0) }
        let saved = MapPlaceSaved(
            mapIds: mapIds, mapOfRoom: Dictionary(uniqueKeysWithValues: roomModels.map { ($0.id, mapIds[0]) }), mainMapId: mapIds[0],
            mapNames: Dictionary(uniqueKeysWithValues: mapIds.enumerated().map { ($1, "\(name) \($0)") })
        )
        let wolf = AdventureResolvedCreature(characterId: UUID(), name: "Wolf", count: 2)
        let located = AdventureGeneratedLocation(
            location: AdventureOutline.Location(place: "crypt", name: name, summary: "The \(name) is cold.", foes: "undead", clue: "a key"),
            rooms: roomModels, saved: saved, plans: [1: AdventureResolvedRoom(creatures: [wolf], loot: "Coins", plot: "")]
        )
        return (located, mapIds)
    }

    private func entries(places: [AdventureGeneratedLocation]) -> [AdventureEntryModel] {
        let outline = AdventureOutline(title: "The Silent Bells", hook: "A bell rings at night.", locations: places.map(\.location), ending: "Free the priest.")
        return AdventureGeneratorAssembler.entries(outline: outline, locations: places, lootTable: nil)
    }

    @Test("A generated Adventure gives the intro, the places with their floors, and the ending")
    func fromGenerated() throws {
        let (first, firstMaps) = location("Old Inn", floors: 1)
        let (second, secondMaps) = location("Crypt", floors: 2)
        let story = try #require(CoMasterStory(title: "The Silent Bells", entries: entries(places: [first, second])))
        #expect(story.intro == "A bell rings at night.")
        #expect(story.places.map(\.name) == ["Old Inn", "Crypt"])
        #expect(story.places.map(\.mapIds) == [firstMaps, secondMaps], "the rooms that matter are no floors")
        #expect(story.places[1].text == "The Crypt is cold.")
        #expect(story.ending == "Free the priest.")
    }

    @Test("An Adventure without a Map has no story")
    func noMap() {
        let plain = [AdventureEntryModel(id: UUID(), name: "Overview", content: "Hello."), AdventureEntryModel(id: UUID(), name: "Ending", content: "Bye.")]
        #expect(CoMasterStory(title: "Plain", entries: plain) == nil)
        #expect(CoMasterStory(title: "Empty", entries: []) == nil)
    }

    @Test("Without an ending entry the ending is empty, and links in a text are replaced by their names")
    func noEnding() throws {
        let map = UUID()
        let link = LinkBuilder.markdown(name: "Old Inn", module: .map, itemId: map)
        let list = [
            AdventureEntryModel(id: UUID(), name: "Overview", content: "Go to the \(link).\n\nMore."),
            AdventureEntryModel(id: UUID(), name: "Inn", content: "Smoky.\n\nMap\n- \(link)")
        ]
        let story = try #require(CoMasterStory(title: "T", entries: list))
        #expect(story.intro == "Go to the Old Inn.")
        #expect(story.ending.isEmpty)
        #expect(story.places.map(\.mapIds) == [[map]])
    }

    @Test("A Co-Master game is set by hours and party")
    func settings() {
        var settings = AdventureGeneratorSettings()
        #expect(settings.places == settings.locationCount)
        #expect(settings.placeSize == settings.size)
        #expect(settings.creatureLimit == .max)
        settings.coMaster = CoMasterSettings(hours: 4, party: CoMasterParty(players: 4, level: 2))
        settings.danger = .moderate
        #expect(settings.places == 3)
        #expect(settings.placeSize == .large)
        #expect(settings.creatureLimit == 3)
        #expect(settings.outlineRequest(language: "English").locationCount == 3)
    }
}
#endif
