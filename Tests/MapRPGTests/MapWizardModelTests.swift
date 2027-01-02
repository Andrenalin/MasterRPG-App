// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import MapRPG

/// The landscape and settlement wizards from the questions to the saved map, and what a map opens: the writer and the save
/// are replaced, except where a map is opened from a map.
@MainActor
@Suite("Map wizard models")
struct MapWizardModelTests {
    /// The two wizards behind one face.
    enum Wizard: String, CaseIterable, Sendable {
        case landscape, settlement
    }

    @MainActor
    private final class Log {
        var saved = 0
        var saveFails = false
        /// Signals, not timeouts, as in `MapGeneratorModelTests`.
        let asked = AsyncStream<Void>.makeStream()
        let answer = AsyncStream<Void>.makeStream()

        func save() -> UUID? {
            saved += 1
            return saveFails ? nil : UUID()
        }
    }

    private enum WriterError: Error { case quota }

    @MainActor
    private struct Driver {
        var begin: () async -> Void
        var create: () -> Void
        var task: () -> Task<Void, Never>?
        var cancelAsking: () -> Void
        var cancelWriting: () -> Void
        var dismiss: () -> Void
        var acknowledge: () -> Void
        var phase: () -> String
        var mapIdToOpen: () -> UUID?
        var unwritten: () -> Int
        var hasPreview: () -> Bool
    }

    private func driver(_ wizard: Wizard, _ log: Log, waits: Bool = false, fails: Bool = false) -> Driver {
        let asked = log.asked.continuation
        let answer = log.answer.stream
        let write: @Sendable (MapPlaceWriterRequest) async throws -> MapPlaceWriterResult = { _ in
            asked.yield()
            if waits {
                for await _ in answer { break }
            }
            if fails { throw WriterError.quota }
            return MapPlaceWriterResult()
        }
        switch wizard {
        case .landscape:
            let sut = MapLandscapeModel(save: { _ in log.save() }, write: write)
            sut.writer = .onDevice
            return Driver(
                begin: {
                    sut.begin()
                    sut.settings.scale = .region
                    sut.settings.hasRoads = true
                    sut.settingsChanged()
                    await sut.waitForPreview()
                },
                create: sut.create, task: { sut.task }, cancelAsking: sut.cancelAsking, cancelWriting: sut.cancelWriting,
                dismiss: sut.dismissResult, acknowledge: sut.acknowledgeUnwrittenPlaces, phase: { "\(sut.phase)" },
                mapIdToOpen: { sut.mapIdToOpen }, unwritten: { sut.unwrittenPlaces }, hasPreview: { sut.preview != nil }
            )
        case .settlement:
            let sut = MapSettlementModel(save: { _, _, _ in log.save() }, write: write)
            sut.writer = .onDevice
            return Driver(
                begin: {
                    sut.begin()
                    await sut.waitForPreview()
                },
                create: sut.create, task: { sut.task }, cancelAsking: sut.cancelAsking, cancelWriting: sut.cancelWriting,
                dismiss: sut.dismissResult, acknowledge: sut.acknowledgeUnwrittenPlaces, phase: { "\(sut.phase)" },
                mapIdToOpen: { sut.mapIdToOpen }, unwritten: { sut.unwrittenPlaces }, hasPreview: { sut.preview != nil }
            )
        }
    }

    @Test("Create saves one map and offers it to be opened", arguments: Wizard.allCases)
    func create(wizard: Wizard) async {
        let log = Log()
        let sut = driver(wizard, log)
        await sut.begin()
        #expect(sut.hasPreview())

        sut.create()
        sut.create()
        await sut.task()?.value

        #expect(log.saved == 1, "a second Create while saving does nothing")
        #expect(sut.mapIdToOpen() != nil)

        sut.dismiss()
        #expect(sut.phase() == "idle")
        #expect(!sut.hasPreview())
    }

    @Test("Cancel while the places are written saves nothing, even when the answer still arrives", arguments: Wizard.allCases)
    func cancelWhileWriting(wizard: Wizard) async {
        let log = Log()
        let sut = driver(wizard, log, waits: true)
        await sut.begin()
        sut.create()
        let running = sut.task()
        for await _ in log.asked.stream { break }
        #expect(sut.phase() == "writing")

        sut.cancelWriting()
        log.answer.continuation.yield()
        await running?.value

        #expect(log.saved == 0)
        #expect(sut.phase() == "asking")
        sut.cancelAsking()
        #expect(sut.phase() == "idle")
        #expect(!sut.hasPreview())
    }

    @Test("A failed save is told, and the wizard can be closed and opened again", arguments: Wizard.allCases)
    func failedSave(wizard: Wizard) async {
        let log = Log()
        log.saveFails = true
        let sut = driver(wizard, log)
        await sut.begin()

        sut.create()
        await sut.task()?.value

        #expect(sut.phase() == "failed")
        #expect(sut.mapIdToOpen() == nil)
        sut.dismiss()
        await sut.begin()
        #expect(sut.phase() == "asking")
    }

    @Test("When the writer fails the map is saved and opens once that was read", arguments: Wizard.allCases)
    func failedWriter(wizard: Wizard) async {
        let log = Log()
        let sut = driver(wizard, log, fails: true)
        await sut.begin()

        sut.create()
        await sut.task()?.value

        #expect(log.saved == 1)
        #expect(sut.unwritten() > 0)
        #expect(sut.mapIdToOpen() == nil)
        sut.acknowledge()
        #expect(sut.mapIdToOpen() != nil)
    }

    // MARK: - Opening a map from a map

    private func landscape(in root: MapRootModel) async throws -> MapModel {
        var settings = MapLandscapeSettings()
        settings.kind = .hills
        settings.size = .medium
        settings.seed = 3
        let landscape = MapLandscapeBuilder.build(settings)
        let texts = MapLandscapeModel.tableTexts(for: landscape, typed: "", code: "en")
        let saved = await root.saveLandscapeMap(
            landscape, name: "Land", description: "", places: texts.places, languageCode: "en",
            pictureStore: MapRootModel.GeneratedPictureStore(add: { _, _ in UUID() }, remove: { _ in })
        )
        let id = try #require(saved)
        return try #require(root.itemController.itemSync(for: id))
    }

    /// The hex of the first village, with what a long press on it offers.
    private func offerOfVillage(_ model: MapDrilldownModel, on map: MapModel) async throws {
        let village = try #require(map.generation?.landscape?.villages.first)
        let index = try #require(map.entries.firstIndex { $0.isHexGrid && MapDrilldown.contains($0.coordinates, village.center) })
        let cell = map.entries[index]
        let targets = MapDrilldown.targets(for: cell.id, on: map)
        await model.makeOffer(targets, entryId: cell.id, of: map)
    }

    @Test("A village that is not there is asked about and made, and is offered as there afterwards")
    func villageFromHex() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await landscape(in: root)
        let sut = MapDrilldownModel(root: root)
        try await offerOfVillage(sut, on: map)
        let choice = try #require(sut.offer?.choices.first)
        #expect(!choice.exists)

        sut.choose(choice)

        #expect(sut.offer == nil)
        #expect(sut.request == nil)
        #expect(sut.villageWizard.phase == .asking)
        sut.villageWizard.writer = .none
        await sut.villageWizard.waitForPreview()
        sut.villageWizard.create()
        await sut.villageWizard.task?.value
        #expect(sut.villageWizard.phase == .finished(choice.mapId))
        #expect(root.itemController.itemSync(for: choice.mapId)?.generation?.parentMapId == map.id)

        sut.created(choice.mapId)
        #expect(sut.request?.mapId == choice.mapId)

        sut.request = nil
        try await offerOfVillage(sut, on: map)
        let again = try #require(sut.offer?.choices.first)
        #expect(again.exists)
        sut.choose(again)
        #expect(sut.request?.mapId == choice.mapId)

        // Back to the map it was opened from.
        let child = try #require(root.itemController.itemSync(for: choice.mapId))
        sut.request = nil
        await sut.goBack(from: child)
        #expect(sut.request?.mapId == map.id)
        await root.itemController.delete(itemId: map.id)
        sut.request = nil
        await sut.goBack(from: child)
        #expect(sut.request == nil)
        #expect(sut.failure == .missing)
    }

    @Test("The next map of a landscape is made when it is not there, with the players on the matching spots")
    func continuing() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await landscape(in: root)
        let sut = MapDrilldownModel(root: root)

        await sut.continueLandscape(toward: .east, from: map, isGame: false)

        #expect(sut.landscapeWizard.phase == .asking)
        sut.landscapeWizard.writer = .none
        await sut.landscapeWizard.waitForPreview()
        sut.landscapeWizard.create()
        await sut.landscapeWizard.task?.value
        let target = MapDrilldown.mapId(toward: .east, from: map)
        #expect(sut.landscapeWizard.phase == .finished(target))

        await sut.continueLandscape(toward: .east, from: map, isGame: false)
        #expect(sut.request?.mapId == target)
    }

    @Test("A neighbour in the trash is not written over: it is offered to be restored")
    func continuingTowardATrashedMap() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await landscape(in: root)
        let sut = MapDrilldownModel(root: root)
        let target = MapDrilldown.mapId(toward: .east, from: map)

        await sut.continueLandscape(toward: .east, from: map, isGame: false)
        sut.landscapeWizard.writer = .none
        await sut.landscapeWizard.waitForPreview()
        sut.landscapeWizard.create()
        await sut.landscapeWizard.task?.value
        #expect(sut.landscapeWizard.phase == .finished(target))
        root.editController.markForDeletion(itemId: target, forceSave: true)

        // Another view, as after the map's wizard is closed: a finished one would not start again.
        let again = MapDrilldownModel(root: root)
        await again.continueLandscape(toward: .east, from: map, isGame: false)

        #expect(again.landscapeWizard.phase != .asking)
        #expect(again.request == nil)
        let way = try #require(again.trashedMap)
        #expect(way.mapId == target)

        await again.restore(way)

        #expect(again.request?.mapId == target)
        #expect(again.trashedMap == nil)
        #expect(root.itemController.itemSync(for: target, noGame: true)?.isHidden == false)
    }

    @Test("A long press on something that opens nothing is left to focus it")
    func longPressOpensNothing() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await landscape(in: root)
        let sut = MapDrilldownModel(root: root)

        #expect(!sut.longPressed(UUID(), of: map))
        #expect(sut.offer == nil)
    }
}
#endif
