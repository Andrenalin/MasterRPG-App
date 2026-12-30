// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import MapRPG

/// The steps from the questions to the saved map, with the writer and the save replaced.
@MainActor
struct MapGeneratorModelTests {
    /// What the model asked the writer and the save for.
    @MainActor
    private final class Log {
        var saved = 0
        var savedPlace: MapGeneratorResult?
        var savedLanguageCode: String?
        var ideas: [String] = []
        /// The writer says that it was asked, and answers when the test lets it (or its task is cancelled). Signals, not
        /// timeouts: other suites build hundreds of places at once and can hold the thread pool for minutes.
        let asked = AsyncStream<Void>.makeStream()
        let answer = AsyncStream<Void>.makeStream()
    }

    private func model(_ log: Log, missing: [Int] = [], waits: Bool = false) -> MapGeneratorModel {
        let asked = log.asked.continuation
        let answer = log.answer.stream
        return MapGeneratorModel(
            save: { place, languageCode in
                log.savedPlace = place
                log.savedLanguageCode = languageCode
                log.saved += 1
                return UUID()
            },
            write: { request in
                await MainActor.run { log.ideas.append(request.idea) }
                asked.yield()
                if waits {
                    for await _ in answer { break }
                }
                return MapRoomWriterResult(missing: missing, failure: missing.isEmpty ? nil : "Out of quota")
            },
            isWriterReady: { true }
        )
    }

    @Test("Nothing is built until the questions are opened")
    func previewIsLazy() async {
        let sut = model(Log())
        #expect(sut.result == nil)
        #expect(sut.layout == nil)

        sut.begin()
        await sut.waitForPreview()

        #expect(sut.result != nil)
        #expect(sut.layout != nil)
    }

    @Test("The idea goes to the writer, and typing it builds no new place")
    func ideaReachesTheWriter() async {
        let log = Log()
        let sut = model(log)
        sut.begin()
        await sut.waitForPreview()

        sut.settings.idea = " a smugglers' den "
        sut.settingsChanged()
        sut.create()
        await sut.task?.value

        #expect(log.ideas == ["a smugglers' den"])
        #expect(log.saved == 1)
        #expect(sut.mapIdToOpen != nil)
    }

    @Test("The generator's own words are in the language picked for the writer, in the preview and in the save")
    func ownWordsFollowThePickedLanguage() async throws {
        let log = Log()
        let sut = model(log)
        sut.begin()
        sut.language = try #require(OutputLanguage.supported.first { $0.id == "de" })
        await sut.waitForPreview()
        let german = MapGeneratorLanguage.with(code: "de") { MapGeneratorBuilder.generate(sut.settings) }
        let english = MapGeneratorLanguage.with(code: "en") { MapGeneratorBuilder.generate(sut.settings) }
        #expect(sut.result?.rooms.map(\.title) == german.rooms.map(\.title))
        #expect(german.rooms.map(\.title) != english.rooms.map(\.title))

        sut.create()
        await sut.task?.value

        #expect(log.savedLanguageCode == "de")
        #expect(log.savedPlace?.rooms.map(\.title) == german.rooms.map(\.title))
    }

    @Test("The parts of a building never need more rooms than there are to hand out", arguments: MapGeneratorBuildingShape.allCases)
    func partsGetRooms(shape: MapGeneratorBuildingShape) {
        for roomCount in 5...20 {
            for seed in 1...40 {
                var settings = MapGeneratorSettings()
                settings.purpose = .tavern
                settings.buildingShape = shape
                settings.roomCount = roomCount
                settings.floors = 3
                settings.hasCellar = true
                settings = settings.normalized()
                var random = MapGeneratorRandom(seed: UInt64(seed))
                let wings = MapGeneratorWingPlanner.plan(settings: settings, hubCounts: true, random: &random)
                let needed = MapGeneratorWingPlanner.requiredRooms(wings, hasCellar: settings.hasCellar, hubCounts: true)
                #expect(wings.count == 1 || needed <= settings.roomCount - 1, "\(roomCount) rooms, seed \(seed)")
            }
        }
    }

    @Test("Cancel while the rooms are written saves nothing, even when the answer still arrives")
    func cancelSavesNothing() async {
        let log = Log()
        let sut = model(log, waits: true)
        sut.begin()
        sut.create()
        let running = sut.task
        for await _ in log.asked.stream { break }

        sut.cancelWriting()
        log.answer.continuation.yield()
        await running?.value

        #expect(log.saved == 0)
        #expect(sut.phase == .asking)
    }

    @Test("Rooms the writer could not describe are told before the map opens")
    func unwrittenRoomsAreTold() async {
        let log = Log()
        let sut = model(log, missing: [2, 5])
        sut.begin()
        sut.create()
        await sut.task?.value

        #expect(sut.unwrittenRooms == 2)
        #expect(sut.writerFailure == "Out of quota")
        #expect(sut.mapIdToOpen == nil)

        sut.acknowledgeUnwrittenRooms()
        #expect(sut.mapIdToOpen != nil)
    }

    @Test("A kind is only read from a room's name as a word of its own")
    func kindNeedsAWholeWord() {
        #expect(MapRoomGenerator.kind(named: "Golden Hall") != .den)
        #expect(MapRoomGenerator.kind(named: "Hidden Cellar Garden") != .den)
        #expect(MapRoomGenerator.kind(named: "3. Kitchen") == .kitchen)
    }

    @Test("Every surface of a generated place knows its floor")
    func surfacesKnowTheirFloor() {
        var settings = MapGeneratorSettings()
        settings.purpose = .library
        settings.roomCount = 40
        settings.floors = 4
        settings.seed = 48357
        let result = MapGeneratorBuilder.generate(settings.normalized())

        #expect(result.plan.surfaces.allSatisfy { $0.story != nil })
        let stories = RoomScanLayout.stories(of: result.plan)
        #expect(result.plan.surfaces.allSatisfy { stories[$0.id] == $0.story })
    }

    @Test("A place that cannot be saved whole leaves no picture behind")
    func failedSaveTakesItsPicturesBack() async throws {
        let root = try await MockRoot.importTestData()
        var settings = MapGeneratorSettings()
        settings.roomCount = 12
        settings.floors = 2
        settings.seed = 7
        let result = MapGeneratorBuilder.generate(settings.normalized())
        try #require(result.stories.count > 1)
        var added: [UUID] = []
        var removed: [UUID] = []

        let saved = await root.saveGeneratedPlace(result, pictureStore: MapRootModel.GeneratedPictureStore(
            add: { _, _ in
                guard added.isEmpty else { return nil }
                added.append(UUID())
                return added[0]
            },
            remove: { removed.append($0) }
        ))

        #expect(saved == nil)
        #expect(removed == added)
        #expect(added.count == 1)
        try await MockRoot.resetTestData(for: root)
    }
}
#endif
