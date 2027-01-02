// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Foundation
import Testing

@testable import AdventureRPG
import CoreRPG
@testable import GeneratorRPG
@testable import MapRPG
import TableRPG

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

    private static func village(_ index: Int, region: UUID) -> AdventureStoryVillage {
        AdventureStoryVillage(
            name: "Village \(index + 1)", regionMapId: region, regionRoomId: UUID(), mapId: UUID(), innRoomId: UUID(),
            innName: "Red Stag", placeRoomId: UUID()
        )
    }

    private struct Story {
        var tree: CoMasterTree
        var places: [AdventureStoryPlace]
    }

    private func story(
        places count: Int, amount: CoMasterStoryAmount = .medium, danger: AdventureGeneratorDanger = .moderate,
        words: AdventureGeneratorTree.Words = .init(texts: AdventureChoiceTexts()),
        written: (inout AdventureStoryPlace) -> Void = { _ in }
    ) throws -> Story {
        let outline = AdventureGeneratorTests.outline(count: count)
        let generated = outline.locations.enumerated().map { index, location -> AdventureGeneratedLocation in
            let mapId = UUID()
            return AdventureGeneratedLocation(
                location: location, rooms: [],
                saved: MapPlaceSaved(mapIds: [mapId], mapOfRoom: [:], mainMapId: mapId, mapNames: [mapId: "Map \(index + 1)"]),
                plans: [:]
            )
        }
        let region = UUID()
        let places = (0..<count).map { index in
            var place = AdventureStoryPlace(village: Self.village(index, region: region))
            written(&place)
            return place
        }
        let entries = AdventureGeneratorTree.entries(
            adventureId: UUID(), outline: outline, locations: generated, lootTable: nil, words: words, story: places,
            telling: AdventureGeneratorTree.Telling(amount: amount, danger: danger, seed: 3)
        )
        return Story(tree: try #require(CoMasterTree(title: outline.title, entries: entries)), places: places)
    }

    private func node(_ name: String, in tree: CoMasterTree) throws -> CoMasterTree.Node {
        try #require(tree.allNodes.first { $0.name == name }, "no step named \(name)")
    }

    /// Whether an ending can be reached from a step, whatever was asked before.
    private func leadsToAnEnding(_ node: CoMasterTree.Node, in tree: CoMasterTree) -> Bool {
        var seen: Set<UUID> = [node.id]
        var open = [node]
        while let next = open.popLast() {
            if next.isEnding { return true }
            for id in next.targetIds where seen.insert(id).inserted {
                if let target = tree.node(id) { open.append(target) }
            }
        }
        return false
    }

    @Test("The story starts with three choices, runs through the places and has three endings, without a dead end",
          arguments: CoMasterStoryAmount.allCases, [1, 4])
    func shape(amount: CoMasterStoryAmount, places: Int) throws {
        let tree = try story(places: places, amount: amount).tree
        #expect(tree.start.name == "The Silent Bells")
        #expect(tree.start.text == "A bell rings at night.")
        #expect(tree.start.options.count == 3)
        let endings = places == 1 ? ["Ending", "The party walks away"] : ["Ending", "The party flees", "The party walks away"]
        #expect(tree.endings.map(\.name).sorted() == endings.sorted(), "with one place nothing is run from")
        #expect(tree.reachableIds.count == tree.allNodes.count, "every step can be reached from the start")
        for step in tree.allNodes {
            #expect(leadsToAnEnding(step, in: tree), "\(step.name) is a dead end")
            // A step must lead on when its questions have been asked and its checks rolled.
            #expect(step.isEnding || step.options.contains { $0.kind == .go } || !step.checks.isEmpty, "\(step.name)")
        }
        let visited = try node("Place 1", in: tree)
        #expect(visited.text == "Something happens.")
        #expect(visited.options.first?.kind == .go)
    }

    @Test("A richer story has more steps, more checks and a second person to talk to")
    func amounts() throws {
        let less = try story(places: 2, amount: .less).tree
        let medium = try story(places: 2, amount: .medium).tree
        let huge = try story(places: 2, amount: .huge).tree

        #expect(less.allNodes.count < medium.allNodes.count)
        #expect(medium.allNodes.count < huge.allNodes.count)
        #expect(less.allNodes.flatMap(\.checks).count < medium.allNodes.flatMap(\.checks).count)
        #expect(try node("Village 1", in: medium).options.filter { $0.kind == .question }.count == 2, "a talk and a side step")
        #expect(try node("Village 1", in: huge).options.filter { $0.kind == .question }.count == 3, "two talks and a side step")
        #expect(try node("Talk with the innkeeper", in: less).options.filter { $0.kind == .question }.count == 3)
        #expect(try node("Talk with the innkeeper", in: less).checks.isEmpty)
        #expect(try node("Talk with the innkeeper", in: huge).options.filter { $0.kind == .question }.count == 5, "four and persuading")
        #expect(try node("Talk with the innkeeper", in: huge).checks.isEmpty, "the roll has a step of its own")
        #expect(try node("the innkeeper: persuading", in: huge).checks.count == 1)
    }

    @Test("Every check names a skill and a difficulty and leads somewhere either way; a deadly story asks for more")
    func checks() throws {
        let easy = try story(places: 2, amount: .huge, danger: .easy).tree.allNodes.flatMap(\.checks)
        let deadly = try story(places: 2, amount: .huge, danger: .deadly).tree.allNodes.flatMap(\.checks)

        #expect(!easy.isEmpty)
        #expect((easy + deadly).allSatisfy { $0.success != nil && $0.failure != nil })
        #expect(easy.contains { $0.title.hasPrefix("Pick Lock: ") })
        #expect(easy.contains { $0.title.hasPrefix("Perception: ") })
        #expect(!easy.contains { $0.title.hasSuffix("extreme") })
        #expect(deadly.allSatisfy { $0.title.hasSuffix("very hard") || $0.title.hasSuffix("extreme") })
    }

    @Test("A step with a check offers nothing else, and there is only one roll in it", arguments: CoMasterStoryAmount.allCases)
    func checksStandAlone(amount: CoMasterStoryAmount) throws {
        let tree = try story(places: 4, amount: amount).tree
        for step in tree.allNodes where !step.checks.isEmpty {
            #expect(step.options.isEmpty, "\(step.name)")
            #expect(step.checks.count == 1, "\(step.name)")
        }
    }

    @Test("A lock that holds sends the party for a key or for help, and both lead inside", arguments: CoMasterStoryAmount.allCases)
    func detour(amount: CoMasterStoryAmount) throws {
        let tree = try story(places: 1, amount: amount).tree
        let held = try node("Place 1: the lock holds", in: tree)
        #expect(held.options.map(\.label) == ["Look for a key", "Get help in Village 1"])
        for name in ["Place 1: the key", "Place 1: help"] {
            let check = try #require(try node(name, in: tree).checks.first)
            for outcome in check.outcomes {
                let next = try #require(tree.node(outcome.targetId))
                #expect(next.options.map(\.label) == ["Go inside"], "\(next.name)")
            }
        }
    }

    @Test("A refused persuasion sends the party to ask around")
    func refused() throws {
        let tree = try story(places: 1).tree
        let refusal = try node("the innkeeper: no more", in: tree)
        #expect(refusal.options.map(\.label) == ["Ask around elsewhere", "Back to Village 1"])
        #expect(try node("the innkeeper: asking around", in: tree).checks.count == 1)
        #expect(try node("the innkeeper: nobody talks", in: tree).text.contains("tired"))
    }

    @Test("The road plays on the region, the village and the door on the village's Map, the place on its own")
    func maps() throws {
        let story = try story(places: 1)
        let village = try #require(story.places[0].village)

        let road = try node("Road to Village 1", in: story.tree)
        #expect(road.mapIds == [village.regionMapId])
        #expect(road.startRoomId == village.regionRoomId)
        let arrival = try node("Village 1", in: story.tree)
        #expect(arrival.mapIds == [village.mapId])
        #expect(arrival.startRoomId == village.innRoomId)
        let entrance = try node("At Place 1", in: story.tree)
        #expect(entrance.mapIds == [village.mapId])
        #expect(entrance.startRoomId == village.placeRoomId)
        #expect(try node("Place 1", in: story.tree).mapIds.first != village.mapId)
    }

    @Test("Four places give two to travel to after the first, and both lead on to the same one")
    func branching() throws {
        let tree = try story(places: 4, amount: .less).tree
        let ways = try node("After Place 1", in: tree).options
        #expect(ways.map(\.label) == ["Travel to Village 2", "Travel to Village 3"])
        for index in [2, 3] {
            #expect(try node("After Place \(index)", in: tree).options.map(\.label) == ["Travel to Village 4"])
        }
        #expect(try node("Place 1", in: tree).options.map(\.kind) == [.go, .retreat])
        #expect(try node("Place 4", in: tree).options.map(\.kind) == [.go], "the last place has no way out of a fight")
    }

    @Test("What the writers gave is used: the person, their questions, the secret and the hidden loot")
    func written() throws {
        let table = AdventureGeneratorAssembler.LootTable(id: UUID(), name: "Cellar Chest")
        var texts = AdventureChoiceTexts()
        texts.choices = ["Order food", nil, "Run away"]
        texts.walkAway = "You walk away."
        let tree = try story(places: 1, words: .init(texts: texts)) { place in
            var talk = AdventureTalk()
            talk.person = "Old Berta"
            talk.exchanges = [.init(question: "Who rings the bell?", answer: "Nobody alive.")]
            talk.secret = "The key is under the stone."
            place.talks = [talk]
            place.scenes.road = "A cart lies across the road."
            place.lootTable = table
        }.tree

        #expect(tree.start.options.map(\.label) == ["Order food", "Look around first", "Run away"])
        #expect(tree.endings.contains { $0.text == "You walk away." })
        let talk = try node("Talk with Old Berta", in: tree)
        #expect(talk.options.first?.label == "Who rings the bell?")
        #expect(talk.options.filter { $0.kind == .question }.count == 4, "plain questions fill up to three, and persuading")
        #expect(try node("Old Berta: Who rings the bell?", in: tree).text == "Nobody alive.")
        #expect(try node("Old Berta: what they keep to themselves", in: tree).text == "The key is under the stone.")
        #expect(try node("Road to Village 1", in: tree).text == "A cart lies across the road.")
        #expect(try node("Place 1: the hidden stash", in: tree).tables.map(\.id) == [table.id])
        #expect(try node("Place 1: nothing more", in: tree).tables.isEmpty)
    }

    @Test("A Table of loot fits anywhere, another one where it shares a word with the place; each is used once if it can be")
    func lootMatching() {
        let crypt = TableCandidate(id: UUID(), name: "Crypt Finds", description: "", tags: [], isLoot: false)
        let chest = TableCandidate(id: UUID(), name: "Chest", description: "", tags: [], isLoot: true)
        let weather = TableCandidate(id: UUID(), name: "Weather", description: "Rain and wind.", tags: [], isLoot: false)

        let matches = AdventureLootMatcher.matches(for: ["The old crypt", "A tavern", "A tower"], in: [weather, crypt, chest])
        #expect(matches.map(\.?.id) == [crypt.id, chest.id, chest.id])
        #expect(AdventureLootMatcher.matches(for: ["A tavern"], in: [weather, crypt]) == [nil])
    }

    @Test("The build saves a world: the region, a village for every place, the places below them, and loot Tables")
    func buildsATree() async throws {
        let root = try await MockRoot.importTestData()
        var settings = AdventureGeneratorSettings()
        settings.coMaster = CoMasterSettings()
        settings.model = .onDevice
        let writers = AdventureGeneratorTests.writers()

        let id = try await root.generateAdventure(outline: AdventureGeneratorTests.outline(count: 2), settings: settings, writers: writers) { _ in }.adventureId

        let tree = try #require(root.coMasterTree(for: id))
        #expect(tree.endings.count == 3)
        #expect(tree.reachableIds.count == tree.allNodes.count)
        let maps = try Set(tree.allNodes.flatMap(\.mapIds)).map { mapId in
            try #require(root.mapRoot.itemController.itemSync(for: mapId))
        }
        let region = try #require(maps.first { $0.category == .landscape })
        let villages = maps.filter { $0.generation?.settlement != nil }
        #expect(villages.count == 2)
        #expect(villages.allSatisfy { $0.generation?.parentMapId == region.id })
        for name in ["Place 1", "Place 2"] {
            let place = try node(name, in: tree)
            let map = try #require(maps.first { $0.id == place.mapIds[0] })
            #expect(villages.contains { $0.id == map.generation?.parentMapId }, "the village opens the Map of its place")
        }
        #expect(tree.allNodes.flatMap(\.tables).count >= 3, "a Table for each place and the adventure's own")
    }

    @Test("Exporting a generated Solo Game takes its Maps, Tables and Characters with it")
    func exportsEverything() async throws {
        let root = try await MockRoot.importTestData()
        var settings = AdventureGeneratorSettings()
        settings.coMaster = CoMasterSettings()
        settings.model = .onDevice

        let id = try await root.generateAdventure(
            outline: AdventureGeneratorTests.outline(count: 2), settings: settings, writers: AdventureGeneratorTests.writers()
        ) { _ in }.adventureId
        let exported = root.exportController.exporting(itemIds: ItemModuleIds(ids: [id], module: .adventure))

        let tree = try #require(root.coMasterTree(for: id))
        let mapIds = Set(tree.allNodes.flatMap(\.mapIds))
        #expect(mapIds.count >= 5, "the region, two villages and two places")
        #expect(mapIds.isSubset(of: exported.ids[.map, default: []]))
        #expect(Set(tree.allNodes.flatMap(\.tables).map(\.id)).isSubset(of: exported.ids[.table, default: []]))
        let pinned = mapIds.compactMap { root.mapRoot.itemController.itemSync(for: $0) }.flatMap(\.mapPins)
            .compactMap(\.characterId)
        #expect(!pinned.isEmpty)
        #expect(Set(pinned).isSubset(of: exported.ids[.value, default: []]))
    }

    @Test("A Solo Game takes a place's loot from the Table folders that are ticked")
    func ownTables() async throws {
        let root = try await MockRoot.importTestData()
        let ids = root.tableRoot.addLootTables(
            [TableLootDraft(name: "Vault", description: "", entries: ["A ring"])], folderName: "My Loot"
        )
        let folder = try #require(root.tableRoot.folderChoices().first { $0.name == "My Loot" })
        var settings = AdventureGeneratorSettings()
        settings.coMaster = CoMasterSettings()
        settings.model = .onDevice
        settings.tableFolderIds = [folder.id]
        var writers = AdventureGeneratorTests.writers()
        writers.loot = { _ in [] }

        let id = try await root.generateAdventure(outline: AdventureGeneratorTests.outline(count: 1), settings: settings, writers: writers) { _ in }.adventureId

        let tree = try #require(root.coMasterTree(for: id))
        #expect(tree.allNodes.flatMap(\.tables).map(\.id) == ids)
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
        let place = try node("Place 1", in: tree)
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
