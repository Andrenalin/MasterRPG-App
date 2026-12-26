// @copyright André Trettin

#if canImport(Testing)
import CoreData
import CoreGraphics
import CoreRPG
import Foundation
import Observation
import SwiftUI
import Testing

@testable import MapRPG

@MainActor
@Suite("Code audit 31: MapRPG bugs")
struct CodeAudit31MapBugTests {
    private func makeSession(map persistentMap: MapModel, broadcasts: @escaping @MainActor () -> Void = {}) -> (MapRootModel, MapEditorSession) {
        let root = MapRootModel.previewFixture(models: [persistentMap])
        let liveMap = root.gameController.gameItem(for: persistentMap.id)
        let session = MapEditorSession(
            map: liveMap,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .gameMaster, displayMode: .master),
            actions: MapEditorActions(sendMapUpdates: broadcasts)
        )
        session.installActionRouter(
            MapEditorActionRouter(
                session: session,
                editController: root.editController,
                mapEditController: MapEditController(editController: root.editController),
                map: liveMap,
                root: root
            )
        )
        return (root, session)
    }

    /// §5.20: the 2D toolbar's hex toggle must reach the players like the 3D table's.
    @Test("The 2D hex toggle while sharing is paused marks the map's structure unshared")
    func hexToggleMarksStructureUnshared() {
        let map = MapModel(id: MapModel.previewId, name: "Hex", width: 600, height: 400)
        let (root, session) = makeSession(map: map)
        session.isStreaming = false

        session.route(.toggleHexGrid)

        #expect(root.rootModel.mapsWithUnsharedStructure.contains(map.id))
    }
    /// §5.21: a new canvas draws an unplaced pin where every renderer places it, not at (0, 0).
    @Test("A new 2D canvas places an unplaced pin at its display location")
    func newCanvasPlacesUnplacedPin() throws {
        let pin = MapPinModel(id: UUID(), name: "Unplaced")
        let map = MapModel(id: MapModel.previewId, name: "Pins", width: 600, height: 400, mapPins: [pin])
        let (root, session) = makeSession(map: map)
        let liveMap = root.gameController.gameItem(for: map.id)
        let expected = try #require(MapPinPlacement.displayPins(liveMap.mapPins, in: liveMap, pinScale: liveMap.pinScale).first)

        #expect(expected.location != .zero)
        #expect(session.pins.mapPins.first?.location == expected.location)
    }
    private func makeEditSession(map persistentMap: MapModel) -> (MapRootModel, MapEditorSession, MapEditController) {
        let root = MapRootModel.previewFixture(models: [persistentMap])
        let stored = root.editController.itemController.itemSync(for: persistentMap.id) ?? persistentMap
        let session = MapEditorSession(
            map: stored,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master),
            actions: MapEditorActions()
        )
        let mapEditController = MapEditController(editController: root.editController)
        mapEditController.prepareWorkingCopy(from: stored, editorModel: session)
        return (root, session, mapEditController)
    }

    /// §5.21: seeding the editor with display locations must not store them for unplaced pins.
    @Test("Committing the map editor keeps an unmoved unplaced pin unplaced")
    func commitKeepsUnplacedPinUnplaced() throws {
        let pin = MapPinModel(id: UUID(), name: "Unplaced")
        let map = MapModel(id: MapModel.previewId, name: "Pins", width: 600, height: 400, mapPins: [pin])
        let (_, session, mapEditController) = makeEditSession(map: map)
        #expect(session.pins.mapPins.first?.location != .zero)

        mapEditController.synchronizeWorkingCopy(editorModel: session)

        #expect(session.workingCopy?.mapPins.first?.location == .zero)
    }

    /// §5.22: Cancel restores the editor's fields only; an edit of the same map made elsewhere stays.
    @Test("Cancel in the map editor keeps an unrelated edit of the same map")
    func cancelKeepsUnrelatedEdit() throws {
        let pin = MapPinModel(id: UUID(), name: "Pin", location: CGPoint(x: 50, y: 50))
        let map = MapModel(id: MapModel.previewId, name: "Before", width: 600, height: 400, mapPins: [pin])
        let (root, session, mapEditController) = makeEditSession(map: map)

        // The editor moves the pin and auto-commits.
        session.pins.mapPins[0].location = CGPoint(x: 300, y: 200)
        mapEditController.commitChanges(editorModel: session)
        // The main window renames the map meanwhile.
        let renamed = try #require(root.editController.itemController.itemSync(for: map.id)?.copy() as? MapModel)
        renamed.name = "After"
        root.editController.save(updated: renamed, message: "rename", forceSave: false)

        mapEditController.discardChanges(editorModel: session)

        let stored = try #require(root.editController.itemController.itemSync(for: map.id))
        #expect(stored.name == "After")
        #expect(stored.mapPins.first?.location == CGPoint(x: 50, y: 50))
    }
    /// §5.23: a description typed in the entry editor for the room selected in the map editor stays.
    @Test("An external text edit of the active room survives the map editor's commit")
    func externalTextOfActiveRoomSurvivesCommit() throws {
        let room = MapEntryModel(id: UUID(), name: "Hall", content: "Old", coordinates: [.zero, CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)])
        let map = MapModel(id: MapModel.previewId, name: "Rooms", entries: [room], width: 600, height: 400)
        let (root, session, mapEditController) = makeEditSession(map: map)
        let working = try #require(session.workingCopy)
        session.editEntries.resetEntries(mapId: map.id, entries: [working[room.id]])

        // The entry editor in the main window changes the room's text.
        let external = try #require(root.editController.itemController.itemSync(for: map.id)?.copy() as? MapModel)
        var edited = external[room.id]
        edited.content = "New description"
        external[room.id] = edited
        root.editController.save(updated: external, message: "text", forceSave: false)
        mapEditController.mergeExternalEntries(newMap: external, editorModel: session)

        mapEditController.commitChanges(editorModel: session)

        let stored = try #require(root.editController.itemController.itemSync(for: map.id))
        #expect(stored[room.id].content == "New description")
    }
    /// §5.25: two reads of the same row are the same map, display config included.
    @Test("Two reads of the same map row give the same display config")
    func repeatedReadsGiveSameDisplayConfig() async throws {
        let store = try PersistentTestStore(bundles: [CoreRPG.Resources.bundle, MapRPG.Resources.bundle])
        let sut = DataController(context: store.context, token: NetworkModules.map.token)
        let itemId = UUID()
        try sut.replaceSync(id: itemId, with: MapModel(id: itemId, name: "Twice"))
        try await sut.save()

        let first = try #require(try await sut.fetch(id: itemId) as? MapModel)
        let second = try #require(try await sut.fetch(id: itemId) as? MapModel)

        #expect(first.displayConfig == second.displayConfig)
    }
}

/// CODE_AUDIT_31 §5.49: map Lows.
@MainActor
@Suite("Code audit 31: MapRPG Lows")
struct CodeAudit31MapLowTests {
    @Test("Pins dropped together lie side by side around the drop point")
    func droppedPinsSpread() {
        let pins = (0..<3).map { _ in MapPinModel(id: UUID(), name: "Orc") }
        let location = CGPoint(x: 100, y: 50)

        let spread = MapPinPlacement.spread(pins, around: location, pinScale: 1)

        #expect(Set(spread.map(\.location.x)).count == 3)
        #expect(spread.allSatisfy { $0.location.y == 50 })
        let xs: [CGFloat] = spread.map(\.location.x)
        let center: CGFloat = xs.reduce(0, +) / CGFloat(xs.count)
        #expect(abs(center - 100) < 0.001)
        #expect(MapPinPlacement.spread([pins[0]], around: location, pinScale: 1).first?.location == pins[0].location)
    }

    @Test("A drop of a character and a photo on the 3D table adds both, side by side")
    func tableDropIsOneSave() async throws {
        let map = MapModel(id: UUID(), name: "Dungeon")
        let root = MapRootModel.previewFixture(models: [map])

        root.addDroppedPins(
            [ItemRowModel(itemId: UUID(), typeId: .value), ItemRowModel(itemId: UUID(), typeId: .photo)],
            itemId: map.id,
            location: CGPoint(x: 10, y: 10)
        )

        #expect(root.gameController.gameItem(for: map.id).mapPins.count == 2)
        let locations = Set(root.gameController.gameItem(for: map.id).mapPins.map(\.location.x))
        #expect(locations.count == 2, "the character and the photo lie side by side")
    }
}

/// CODE_AUDIT_31 §7.2: focusing a room wrote the CRDT entries array once per cell.
@MainActor
@Suite("Code audit 31: map performance")
struct CodeAudit31MapPerformanceTests {
    /// Counts the writes rather than timing them: a stopwatch depends on what else the machine does.
    @Test("Focusing a room on a 20,000-cell map is one write")
    func focusOnLargeMapIsOneWrite() {
        let cells = (0..<20_000).map { index in
            MapEntryModel(id: UUID(), name: "Cell \(index)", content: "", coordinates: [], isShown: false)
        }
        let map = MapModel(id: UUID(), name: "Hex", entries: cells)
        let target = cells[10_000]
        let counter = EntriesWriteCounter()
        counter.track(map)

        map.focused(target)

        #expect(counter.writes == 1)
        #expect(map.entries.filter(\.focused).map(\.id) == [target.id])
    }
}

/// How often `entries` of a map is written: observation reports the next write only, so each
/// report starts observing again.
@MainActor
private final class EntriesWriteCounter {
    private(set) var writes = 0

    func track(_ map: MapModel) {
        withObservationTracking {
            _ = map.entries
        } onChange: {
            MainActor.assumeIsolated {
                self.writes += 1
                self.track(map)
            }
        }
    }
}
#endif
