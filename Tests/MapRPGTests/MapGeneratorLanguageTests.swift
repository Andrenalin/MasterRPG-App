// @copyright André Trettin

import Foundation
import Testing

@testable import MapRPG

@Suite("Map generator language")
struct MapGeneratorLanguageTests {
    private static func house() -> MapGeneratorSettings {
        var settings = MapGeneratorSettings()
        settings.structure = .building
        settings.purpose = .house
        settings.roomCount = 12
        settings.floors = 2
        settings.seed = 4242
        return settings
    }

    @Test("The generator's own words follow the language asked for, not the app's")
    func wordsFollowTheLanguage() {
        let german = MapGeneratorLanguage.with(code: "de") { MapGeneratorLanguage.string(MapGeneratorKind.pantry.profile.name) }
        let english = MapGeneratorLanguage.with(code: "en") { MapGeneratorLanguage.string(MapGeneratorKind.pantry.profile.name) }
        #expect(german == "Vorratskammer")
        #expect(english == "Pantry")
    }

    @Test("A language without words gets English, not the app's language")
    func unsupportedLanguageGetsEnglish() {
        let text = MapGeneratorLanguage.with(code: "ja") { MapGeneratorLanguage.string(MapGeneratorKind.pantry.profile.name) }
        #expect(text == "Pantry")
    }

    @Test("A place generated in German has German room names and labels")
    func placeIsInGerman() throws {
        let result = MapGeneratorLanguage.with(code: "de") { MapGeneratorBuilder.generate(Self.house()) }
        let titles = Set(result.rooms.map(\.title))
        #expect(!titles.contains("Pantry"))
        #expect(!titles.contains("Kitchen"))
        let withExits = try #require(result.rooms.first { !$0.exits.isEmpty && !$0.isPassage })
        let content = MapGeneratorLanguage.with(code: "de") { result.entryContent(of: withExits) }
        #expect(content.contains("Ausgänge"))
        #expect(!content.contains("Exits"))
    }

    @Test("The furniture of a saved place is named in the story's language")
    func furnitureNamesFollowTheLanguage() {
        let result = MapGeneratorBuilder.generate(Self.house())
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        let names = { (code: String) in
            MapGeneratorLanguage.with(code: code) { layout.furnitureEntries().map(\.name) }
        }

        let german = names("de")
        let english = names("en")

        #expect(!english.isEmpty)
        #expect(german.count == english.count)
        #expect(german != english)
    }

    @Test("Without a language the words stay as they were")
    func defaultIsUnchanged() {
        let plain = MapGeneratorBuilder.generate(Self.house())
        let same = MapGeneratorLanguage.with(code: nil) { MapGeneratorBuilder.generate(Self.house()) }
        #expect(plain.rooms.map(\.title) == same.rooms.map(\.title))
    }
}
