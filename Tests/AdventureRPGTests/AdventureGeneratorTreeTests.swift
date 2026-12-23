// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Foundation
import Testing

@testable import AdventureRPG
import CoreRPG
@testable import GeneratorRPG
@testable import MapRPG

/// "New Co-Master Game": the Adventure the generator saves is a decision tree.
@MainActor
@Suite("Co-Master decision tree generator")
struct AdventureGeneratorTreeTests {
    @Test("Up to three places follow each other; from four on the second step has two places to choose between")
    func layers() {
        #expect(AdventureGeneratorTree.layers(placeCount: 0).isEmpty)
        #expect(AdventureGeneratorTree.layers(placeCount: 1) == [[0]])
        #expect(AdventureGeneratorTree.layers(placeCount: 3) == [[0], [1], [2]])
        #expect(AdventureGeneratorTree.layers(placeCount: 4) == [[0], [1, 2], [3]])
        #expect(AdventureGeneratorTree.layers(placeCount: 6) == [[0], [1, 2], [3], [4], [5]])
    }

    private func tree(places count: Int, words: AdventureGeneratorTree.Words = .init(texts: AdventureChoiceTexts())) throws -> CoMasterTree {
        let outline = AdventureGeneratorTests.outline(count: count)
        let generated = outline.locations.enumerated().map { index, location -> AdventureGeneratedLocation in
            let mapId = UUID()
            return AdventureGeneratedLocation(
                location: location, rooms: [],
                saved: MapPlaceSaved(mapIds: [mapId], mapOfRoom: [:], mainMapId: mapId, mapNames: [mapId: "Map \(index + 1)"]),
                plans: [:]
            )
        }
        let entries = AdventureGeneratorTree.entries(adventureId: UUID(), outline: outline, locations: generated, lootTable: nil, words: words)
        return try #require(CoMasterTree(title: outline.title, entries: entries))
    }

    @Test("The story starts with three choices, looks around, runs through the places and has three endings")
    func shapeWithThreePlaces() throws {
        let tree = try tree(places: 3)
        #expect(tree.start.name == "The Silent Bells")
        #expect(tree.start.text == "A bell rings at night.")
        #expect(tree.start.options.count == 3)
        #expect(tree.allNodes.count == 3 + 2 + 3, "start, looking around, three places and three endings")
        #expect(tree.endings.count == 3)
        #expect(tree.reachableIds.count == tree.allNodes.count, "every step can be reached from the start")

        let places = tree.allNodes.filter(\.hasMap)
        #expect(places.map(\.name) == ["Place 1", "Place 2", "Place 3"])
        #expect(places[0].options.map(\.kind) == [.go, .retreat])
        #expect(places[1].options.map(\.kind) == [.go, .retreat])
        #expect(places[2].options.map(\.kind) == [.go], "the last place has no way out of a fight")
        #expect(places[0].options[0].targetId == places[1].id)
        #expect(places[2].options[0].targetId == tree.endings.first { $0.name == "Ending" }?.id)
        #expect(places[0].text == "Something happens.")
    }

    @Test("Every way of the start ends: straight on, after looking around, and giving up")
    func startPaths() throws {
        let tree = try tree(places: 2)
        let firstPlace = try #require(tree.allNodes.first { $0.hasMap })
        #expect(tree.start.options[0].targetId == firstPlace.id)
        let look = try #require(tree.node(tree.start.options[1].targetId))
        #expect(look.options.map(\.targetId).first == firstPlace.id)
        let walkAway = try #require(tree.node(tree.start.options[2].targetId))
        #expect(walkAway.isEnding)
        #expect(look.options.last?.targetId == walkAway.id)
    }

    @Test("Four places give two to choose between after the first, and both lead on to the same one")
    func branching() throws {
        let tree = try tree(places: 4)
        let places = tree.allNodes.filter(\.hasMap)
        #expect(places.map(\.name) == ["Place 1", "Place 2", "Place 3", "Place 4"])
        let forks = places[0].options.filter { $0.kind == .go }
        #expect(forks.map(\.targetId) == [places[1].id, places[2].id])
        #expect(places[1].options.first?.targetId == places[3].id)
        #expect(places[2].options.first?.targetId == places[3].id)
        #expect(tree.reachableIds.count == tree.allNodes.count)
    }

    @Test("What the writer gave is used, plain words fill the rest")
    func words() throws {
        var texts = AdventureChoiceTexts()
        texts.choices = ["Order food", nil, "Run away"]
        texts.walkAway = "You walk away."
        let tree = try tree(places: 2, words: .init(texts: texts))
        #expect(tree.start.options.map(\.label) == ["Order food", "Look around first", "Run away"])
        #expect(tree.endings.contains { $0.text == "You walk away." })
    }

    @Test("The Co-Master build saves a Map for every place and an Adventure that is a decision tree")
    func buildsATree() async throws {
        let root = try await MockRoot.importTestData()
        var settings = AdventureGeneratorSettings()
        settings.coMaster = CoMasterSettings()
        settings.model = .onDevice
        let writers = AdventureGeneratorTests.writers()

        let id = try await root.generateAdventure(outline: AdventureGeneratorTests.outline(count: 2), settings: settings, writers: writers) { _ in }.adventureId

        let tree = try #require(root.coMasterTree(for: id))
        #expect(tree.endings.count == 3)
        #expect(tree.allNodes.filter(\.hasMap).count == 2)
        #expect(tree.reachableIds.count == tree.allNodes.count)
        let place = try #require(tree.allNodes.first { $0.hasMap })
        let map = try #require(root.mapRoot.itemController.itemSync(for: place.mapIds[0]))
        #expect(!map.entries.isEmpty)
    }

    @Test("The rooms of a Co-Master story offer what the writer wrote, and plain sentences in the story's language where it wrote nothing")
    func roomsOfferActions() async throws {
        let root = try await MockRoot.importTestData()
        var settings = AdventureGeneratorSettings()
        settings.coMaster = CoMasterSettings()
        settings.model = .onDevice
        settings.language = try #require(OutputLanguage.supported.first { $0.id == "de" })
        var writers = AdventureGeneratorTests.writers()
        writers.roomStories = { request in
            // Only the search and a risk for the first room; the bodies and the listening are left to the generator.
            guard let room = request.rooms.first else { return AdventureRoomStoryResult() }
            return AdventureRoomStoryResult(rooms: [room.number: .init(
                search: "You find a lamp.", risk: .init(label: "Pick the lock", success: "It opens.", failure: "It jams.")
            )])
        }

        let id = try await root.generateAdventure(outline: AdventureGeneratorTests.outline(count: 1), settings: settings, writers: writers) { _ in }.adventureId

        let tree = try #require(root.coMasterTree(for: id))
        let place = try #require(tree.allNodes.first { $0.hasMap })
        let map = try #require(root.mapRoot.itemController.itemSync(for: place.mapIds[0]))
        // The actions stand in the rooms' entries of the Adventure; the Map only links them.
        #expect(map.entries.allSatisfy { CoMasterRoomActions(content: $0.content).isEmpty })
        let text = try #require(tree.rooms.values.first { $0.contains("You find a lamp.") })
        let room = CoMasterRoomActions(content: text)
        #expect(room.search == "You find a lamp.")
        #expect(room.gamble == CoMasterRoomActions.Gamble(label: "Pick the lock", success: "It opens.", failure: "It jams."))
        #expect(room.bodies == "Ihr durchsucht die Leichen und findet nichts Brauchbares.")
        #expect(room.listen?.hasPrefix("Hinter der Tür hört ihr etwas: ") == true)
        #expect(text.contains("Creatures:") || text.contains("Loot:"), "the writer's lines come after the stock of the room")
    }

    @Test("An Adventure of the plain generator is no decision tree")
    func plainIsNoTree() async throws {
        let root = try await MockRoot.importTestData()
        var settings = AdventureGeneratorSettings()
        settings.size = .small
        let id = try await root.generateAdventure(outline: AdventureGeneratorTests.outline(count: 2), settings: settings, writers: AdventureGeneratorTests.writers()) { _ in }.adventureId
        #expect(root.coMasterTree(for: id) == nil)
    }
}
#endif
