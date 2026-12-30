// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Foundation
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
import CoreRPG
@testable import GeneratorRPG
@testable import MapRPG
@testable import PhotoRPG
@testable import TableRPG

/// What a stub of the describing step was asked: the items of each group, and the language.
@MainActor
private final class DescribedGroups {
    var counts: [Int] = []
    var language = ""

    func record(counts: [Int], language: String) {
        self.counts = counts
        self.language = language
    }
}

/// "New Adventure from Generator": the questions, the outline, and the Adventure that is saved.
@MainActor
@Suite("Adventure generator")
struct AdventureGeneratorTests {
    static func outline(count: Int = 2) -> AdventureOutline {
        let places = ["tavern with an inn", "crypt", "temple", "manor house"]
        return AdventureOutline(
            title: "The Silent Bells", hook: "A bell rings at night.",
            locations: (0..<count).map {
                AdventureOutline.Location(place: places[$0 % places.count], name: "Place \($0 + 1)", summary: "Something happens.", foes: "undead", clue: "a rusted key")
            },
            ending: "Free the priest."
        )
    }

    final class Recorder {
        var builds = 0
        var rewrites = 0
        var outlineRequests: [AdventureOutlineRequest] = []
    }

    static func steps(recorder: Recorder = Recorder(), models: [AdventureWriterModel] = [.onDevice, .privateCloud], outlineError: (any Error)? = nil, buildError: (any Error)? = nil) -> AdventureGeneratorSteps {
        AdventureGeneratorSteps(
            availableModels: { models },
            folders: { [CharacterFolderChoice(id: UUID(), name: "Undead", count: 3)] },
            outline: { request in
                recorder.outlineRequests.append(request)
                if let outlineError { throw outlineError }
                return outline(count: request.locationCount)
            },
            rewrite: { _, _, _ in
                recorder.rewrites += 1
                return AdventureOutline.Location(place: "crypt", name: "New Place", summary: "Different.")
            },
            build: { _, _, _ in
                recorder.builds += 1
                if let buildError { throw buildError }
                return AdventureGeneratorOutcome(adventureId: UUID())
            }
        )
    }

    /// Lets the model's task run.
    static func settle(
        _ model: AdventureGeneratorModel, sourceLocation: SourceLocation = #_sourceLocation,
        until done: (AdventureGeneratorModel.Phase) -> Bool
    ) async {
        let isSettled = await awaitCondition { done(model.phase) }
        #expect(isSettled, "the model stayed in \(model.phase)", sourceLocation: sourceLocation)
    }

    // MARK: - Model

    @Test("The questions open with a model this device has, and a new seed")
    func begins() {
        let model = AdventureGeneratorModel(steps: Self.steps(models: [.privateCloud]))
        model.begin()
        #expect(model.phase == .asking)
        #expect(model.settings.model == .privateCloud)
        #expect(model.folders.count == 1)
    }

    @Test("Without any model the outline cannot be written")
    func needsAModel() {
        let model = AdventureGeneratorModel(steps: Self.steps(models: []))
        model.begin()
        #expect(!model.isWriterAvailable)
        model.createOutline()
        #expect(model.phase == .asking)
    }

    @Test("The outline is asked for with the answers, then reviewed, and a place can be removed but not the last one")
    func outlineAndReview() async {
        let recorder = Recorder()
        let model = AdventureGeneratorModel(steps: Self.steps(recorder: recorder))
        model.begin()
        model.settings.locationCount = 3
        model.settings.start = .temple
        model.settings.idea = "a missing priest"
        model.createOutline()
        await Self.settle(model) { $0 == .reviewing }
        #expect(model.phase == .reviewing)
        #expect(model.showsOutline)
        #expect(recorder.outlineRequests.first?.locationCount == 3)
        #expect(recorder.outlineRequests.first?.startPlace == "temple")
        #expect(recorder.outlineRequests.first?.idea == "a missing priest")
        #expect(model.outline?.locations.count == 3)
        model.removeLocation(at: 0)
        model.removeLocation(at: 0)
        model.removeLocation(at: 0)
        #expect(model.outline?.locations.count == 1)
    }

    @Test("A place written again keeps its id and takes the new text")
    func rewrites() async {
        let model = AdventureGeneratorModel(steps: Self.steps())
        model.begin()
        model.createOutline()
        await Self.settle(model) { $0 == .reviewing }
        let id = model.outline?.locations[1].id
        model.rewriteLocation(at: 1)
        #expect(await awaitCondition { model.rewritingIndex == nil && model.outline?.locations[1].name == "New Place" })
        #expect(model.outline?.locations[1].name == "New Place")
        #expect(model.outline?.locations[1].id == id)
    }

    @Test("Create builds and finishes with the new Adventure")
    func creates() async {
        let recorder = Recorder()
        let model = AdventureGeneratorModel(steps: Self.steps(recorder: recorder))
        model.begin()
        model.createOutline()
        await Self.settle(model) { $0 == .reviewing }
        model.create()
        await Self.settle(model) { if case .finished = $0 { true } else { false } }
        guard case .finished = model.phase else { Issue.record("not finished: \(model.phase)"); return }
        #expect(recorder.builds == 1)
    }

    /// CODE_AUDIT_32 §5.81
    @Test("A cleared title or place name makes nothing")
    func clearedNames() async {
        let recorder = Recorder()
        let model = AdventureGeneratorModel(steps: Self.steps(recorder: recorder))
        model.begin()
        model.createOutline()
        await Self.settle(model) { $0 == .reviewing }
        #expect(model.canCreate)

        let title = model.outline?.title ?? ""
        model.outline?.title = "  "
        #expect(!model.canCreate)
        model.create()
        #expect(model.phase == .reviewing)

        model.outline?.title = title
        model.outline?.locations[0].name = ""
        #expect(!model.canCreate)
        #expect(recorder.builds == 0)
    }

    @Test("A failed outline goes back to the questions, a failed build back to the outline")
    func failures() async {
        struct Boom: Error {}
        let outlineFails = AdventureGeneratorModel(steps: Self.steps(outlineError: Boom()))
        outlineFails.begin()
        outlineFails.createOutline()
        await Self.settle(outlineFails) { $0 == .failed(.outline) }
        #expect(outlineFails.phase == .failed(.outline))
        outlineFails.dismissFailure()
        #expect(outlineFails.phase == .asking)

        let buildFails = AdventureGeneratorModel(steps: Self.steps(buildError: Boom()))
        buildFails.begin()
        buildFails.createOutline()
        await Self.settle(buildFails) { $0 == .reviewing }
        buildFails.create()
        await Self.settle(buildFails) { $0 == .failed(.build) }
        #expect(buildFails.phase == .failed(.build))
        buildFails.dismissFailure()
        #expect(buildFails.phase == .reviewing)
        #expect(buildFails.outline != nil)
    }

    // MARK: - Settings

    @Test("The first place is kept up, a haunting goes to ruins")
    func conditions() {
        var settings = AdventureGeneratorSettings()
        settings.kind = .mystery
        #expect(settings.condition(ofLocation: 0) == .intact)
        #expect(settings.condition(ofLocation: 1) == .worn)
        settings.kind = .haunting
        #expect(settings.condition(ofLocation: 0) == .worn)
        #expect(settings.condition(ofLocation: 2) == .ruined)
    }

    @Test("The outline request names only places the map generator can build")
    func requestPlaces() {
        let request = AdventureGeneratorSettings().outlineRequest(language: "German")
        #expect(request.places.contains { $0.name == "tavern with an inn" })
        #expect(request.places.count == MapPlaces.choices(in: .fantasy).count)
        #expect(request.language == "German")
        #expect((AdventureGeneratorSettings.locationCountRange).contains(request.locationCount))
    }

    // MARK: - Texts

    @Test("A room's lines link its creatures, the loot table and what the story needs")
    func roomText() {
        let wolf = AdventureResolvedCreature(characterId: UUID(), name: "Wolf", count: 3)
        let boss = AdventureResolvedCreature(characterId: UUID(), name: "Cult Leader", count: 1)
        let table = AdventureGeneratorAssembler.LootTable(id: UUID(), name: "Loot")
        let text = AdventureGeneratorAssembler.roomText(
            AdventureResolvedRoom(creatures: [wolf, boss], loot: "Silver coins", plot: "A rusted key"), lootTable: table
        )
        #expect(text.contains(LinkBuilder.markdown(name: "Wolf", module: .value, itemId: wolf.characterId) + " ×3"))
        #expect(text.contains(LinkBuilder.markdown(name: "Cult Leader", module: .value, itemId: boss.characterId)))
        #expect(!text.contains("Cult Leader](") || !text.contains("×1"))
        #expect(text.contains("Silver coins"))
        #expect(text.contains(LinkBuilder.markdown(name: "Loot", module: .table, itemId: table.id)))
        #expect(text.contains("A rusted key"))
        #expect(AdventureGeneratorAssembler.roomText(AdventureResolvedRoom(), lootTable: table).isEmpty)
        #expect(AdventureGeneratorAssembler.pins(of: AdventureResolvedRoom(creatures: [wolf])) == [.init(characterId: wolf.characterId, count: 3)])
    }

    // MARK: - Build

    /// A fake writer: the first room that is no passage holds two of the first library creature and three new acolytes, with
    /// loot and the clue.
    static func writers(lootEntries: [String] = ["Copper coins", "A silver ring", "A cracked lantern", "Old maps", "A dagger", "A healing herb"]) -> AdventureGeneratorWriters {
        AdventureGeneratorWriters(
            encounters: { request in
                guard let room = request.rooms.first(where: { !$0.isPassage }) else { return AdventureEncounterResult() }
                var creatures: [AdventureEncounterResult.Creature] = []
                if let first = request.candidates.first { creatures.append(.init(source: .library(first.id), count: 2)) }
                creatures.append(.init(source: .new("Cult acolyte"), count: 3))
                return AdventureEncounterResult(
                    rooms: [room.number: .init(creatures: creatures, loot: "Silver coins", plot: "A rusted key")],
                    newCreatures: ["Cult acolyte": "A robed believer."]
                )
            },
            loot: { _ in lootEntries }
        )
    }

    @Test("The build saves Maps with hidden pins, the Characters, the loot Table and the Adventure with its links")
    func buildsTheAdventure() async throws {
        let root = try await MockRoot.importTestData()
        let library = root.characterRoot.addGeneratedCreatures(["Skeleton": "Rattling bones."], folderName: "Undead")
        let skeletonId = try #require(library["Skeleton"])
        let folder = try #require(root.characterRoot.folderChoices().first { $0.name == "Undead" })
        var settings = AdventureGeneratorSettings()
        settings.folderIds = [folder.id]
        settings.size = .small
        settings.model = .onDevice

        let id = try await root.generateAdventure(outline: Self.outline(count: 2), settings: settings, writers: Self.writers()) { _ in }.adventureId

        let adventure = try #require(root.itemController.itemSync(for: id))
        #expect(adventure.name == "The Silent Bells")
        #expect(adventure.entries.count == 4)
        #expect(adventure.entries[1].name == "Place 1")
        #expect(adventure.entries[2].name == "Place 2")

        // The new creature is one simple Character in a folder of its own, the library one was used as it is.
        let acolytes = root.characterRoot.creatureCandidates(inFolders: Set(root.characterRoot.folderChoices().map(\.id))).filter { $0.name == "Cult acolyte" }
        #expect(acolytes.count == 1)
        let acolyte = try #require(acolytes.first)
        #expect(adventure.entries[1].content.contains(LinkBuilder.address(module: .value, itemId: acolyte.id)))
        #expect(adventure.entries[1].content.contains(LinkBuilder.address(module: .value, itemId: skeletonId)))

        // The Maps of the places (the test data has Maps of its own) hold hidden pins in their rooms.
        let content = adventure.entries.map(\.content).joined(separator: "\n")
        let maps = root.mapRoot.itemController.itemDataModel.items.compactMap { root.mapRoot.itemController.itemSync(for: $0) }
            .filter { content.contains(LinkBuilder.address(module: .map, itemId: $0.id)) }
        #expect(maps.count >= 2)
        let pins = maps.flatMap(\.mapPins)
        #expect(!pins.isEmpty)
        #expect(pins.allSatisfy { !$0.isShown && $0.characterId != nil })
        #expect(pins.filter { $0.characterId == acolyte.id }.count == 6)
        #expect(pins.filter { $0.characterId == skeletonId }.count == 4)
        let rooms = maps.flatMap(\.entries).filter { $0.content.contains(LinkBuilder.address(module: .value, itemId: acolyte.id)) }
        #expect(rooms.count == 2)
        for room in rooms {
            #expect(room.content.contains("A rusted key"))
            #expect(room.content.contains("Silver coins"))
        }

        // The loot table.
        let tables = root.tableRoot.itemController.itemDataModel.items.compactMap { root.tableRoot.itemController.itemSync(for: $0) }
            .filter { $0.category == .loot }
        #expect(tables.count == 1)
        #expect(tables.first?.entries.count == 6)
        #expect(adventure.entries.last?.content.contains(LinkBuilder.address(module: .table, itemId: try #require(tables.first).id)) == true)
    }

    @Test("The Characters, Maps, Photos and the loot Table stand in folders named like the Adventure, and the model describes them in the output language")
    func filesAndDescribesEverything() async throws {
        let root = try await MockRoot.importTestData()
        var settings = AdventureGeneratorSettings()
        settings.size = .small
        settings.language = try #require(OutputLanguage.supported.first { $0.id == "de" })
        var writers = Self.writers()
        let described = DescribedGroups()
        writers.describe = { groups, language, _ in described.record(counts: groups.map(\.items.count), language: language.id) }

        let id = try await root.generateAdventure(outline: Self.outline(count: 2), settings: settings, writers: writers) { _ in }.adventureId

        let title = "The Silent Bells"
        let adventure = try #require(root.itemController.itemSync(for: id))
        #expect(adventure.parentId == nil, "the Adventure itself is not filed")

        func folder<Controller: ItemControllable>(of controller: Controller) throws -> Controller.Model {
            let folders = controller.itemDataModel.items.compactMap { controller.itemSync(for: $0) }.filter { $0.category == .folder && $0.name == title }
            #expect(folders.count == 1)
            return try #require(folders.first)
        }

        let characters = root.characterRoot.itemController
        let characterFolder = try folder(of: characters)
        let acolyte = try #require(characters.itemDataModel.items.compactMap { characters.itemSync(for: $0) }.first { $0.name == "Cult acolyte" })
        #expect(acolyte.parentId == characterFolder.id)

        let tables = root.tableRoot.itemController
        let tableFolder = try folder(of: tables)
        let lootTable = try #require(tables.itemDataModel.items.compactMap { tables.itemSync(for: $0) }.first { $0.category == .loot })
        #expect(lootTable.parentId == tableFolder.id)

        let maps = root.mapRoot.itemController
        let mapFolder = try folder(of: maps)
        let content = adventure.entries.map(\.content).joined(separator: "\n")
        let placeMaps = maps.itemDataModel.items.compactMap { maps.itemSync(for: $0) }
            .filter { content.contains(LinkBuilder.address(module: .map, itemId: $0.id)) }
        #expect(placeMaps.count >= 2)
        #expect(placeMaps.allSatisfy { $0.parentId == mapFolder.id })

        // The picture of a Map is a Photo in a folder of the same name, with the description and the tags of its Map.
        let photos = root.photoRoot.itemControllable
        let photoFolder = try folder(of: photos)
        for map in placeMaps {
            let photo = try #require(map.photoId.flatMap { photos.itemSync(for: $0) })
            #expect(photo.parentId == photoFolder.id)
            #expect(photo.description == map.description)
            #expect(photo.tags == map.tags)
        }

        // The model is asked for the Table, the Maps, the Characters and the Adventure, in the language the game master picked.
        #expect(described.language == "de")
        #expect(described.counts.count == 4)
        #expect(described.counts.first == 1)
        #expect(described.counts[1] == placeMaps.count)
        #expect(described.counts.last == 1)
    }

    @Test("Without loot lines there is no Table, and a creature the library lacks is made once for all places")
    func buildsWithoutLoot() async throws {
        let root = try await MockRoot.importTestData()
        var settings = AdventureGeneratorSettings()
        settings.size = .small
        let id = try await root.generateAdventure(outline: Self.outline(count: 2), settings: settings, writers: Self.writers(lootEntries: [])) { _ in }.adventureId
        #expect(root.itemController.itemSync(for: id)?.entries.last?.name == "Ending")
        let tables = root.tableRoot.itemController.itemDataModel.items.compactMap { root.tableRoot.itemController.itemSync(for: $0) }
            .filter { $0.category == .loot }
        #expect(tables.isEmpty)
        let folders = root.characterRoot.folderChoices().filter { $0.name.contains("Silent Bells") }
        #expect(folders.count == 1)
        #expect(folders.first?.count == 1)
    }

    @Test("A cancelled build saves nothing")
    func cancelledBuildSavesNothing() async throws {
        let root = try await MockRoot.importTestData()
        let before = root.itemController.itemDataModel.items.count
        let task = Task { @MainActor in
            try await root.generateAdventure(outline: Self.outline(count: 2), settings: AdventureGeneratorSettings(), writers: Self.writers()) { _ in }
        }
        task.cancel()
        _ = try? await task.value
        #expect(root.itemController.itemDataModel.items.count == before)
    }
}

#endif
