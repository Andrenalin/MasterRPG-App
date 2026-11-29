// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

// MARK: - §5 Bugs

/// CODE_AUDIT_30 §5.3: drawing places an unplaced pin in `MapPinPlacement.defaultRoom`, so
/// visibility and room membership must use the same room, not `entries.first`.
@MainActor
@Suite("Code audit 30 – unplaced pins")
struct CodeAudit30UnplacedPinTests {
    private let square = [CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 100), CGPoint(x: 200, y: 200), CGPoint(x: 100, y: 200)]

    @Test("An unplaced monster drawn in a revealed room is shown and joins that room's battle")
    func unplacedPinFollowsTheDrawnRoom() throws {
        let crypt = MapEntryModel(id: UUID(), name: "Crypt", content: "", coordinates: square, isShown: false)
        let hall = MapEntryModel(id: UUID(), name: "Hall", content: "", coordinates: square.map { CGPoint(x: $0.x + 300, y: $0.y) }, isShown: true)
        let pin = MapPinModel(id: UUID(), name: "Ogre", characterId: UUID(), location: .zero)
        let map = MapModel(id: UUID(), name: "Dungeon", entries: [crypt, hall], mapPins: [pin])
        #expect(MapPinPlacement.defaultRoom(in: map)?.id == hall.id, "drawn in the revealed hall")

        #expect(map.isPinVisibleToPlayers(pin))
        #expect(map.isPin(pin, in: hall))
        #expect(!map.isPin(pin, in: crypt))
    }

    @Test("An unplaced monster drawn in an unrevealed room is not sent, whatever the first entry says")
    func unplacedPinInHiddenDrawnRoomIsHidden() throws {
        // A note entry without an area comes first and is shown.
        let note = MapEntryModel(id: UUID(), name: "Notes", content: "", coordinates: [], isShown: true)
        let vault = MapEntryModel(id: UUID(), name: "Vault", content: "", coordinates: square, isShown: false)
        let pin = MapPinModel(id: UUID(), name: "Lich", characterId: UUID(), location: .zero)
        let map = MapModel(id: UUID(), name: "Tomb", entries: [note, vault], mapPins: [pin])
        #expect(MapPinPlacement.defaultRoom(in: map)?.id == vault.id)

        #expect(!map.isPinVisibleToPlayers(pin), "no fog leak")
        #expect(map.isPin(pin, in: vault))
        #expect(!map.isPin(pin, in: note))
    }
}

@MainActor
@Suite("Code audit 30 – Map lows")
struct CodeAudit30MapLowTests {
    private let square = [CGPoint(x: 100, y: 100), CGPoint(x: 400, y: 100), CGPoint(x: 400, y: 400), CGPoint(x: 100, y: 400)]

    @Test("Pins added to a room do not land on the pins already standing there (§5.43)")
    func cascadeAvoidsStandingPins() throws {
        let room = MapEntryModel(id: UUID(), name: "Hall", content: "", coordinates: square, isShown: true)
        let first = MapPinPlacement.cascade(pins: [MapPinModel(id: UUID(), name: "Orc")], in: room, pinScale: 1)
        let map = MapModel(id: UUID(), name: "Keep", entries: [room], mapPins: first)

        let added = MapPinPlacement.cascade(pins: [MapPinModel(id: UUID(), name: "Goblin")], into: room.id, of: map)

        #expect(added.count == 1)
        #expect(added.first?.location != first.first?.location)
    }

    @Test("A saved game keeps no session-only health or highlight (§5.43)")
    func savedGameDropsSessionState() {
        let pin = MapPinModel(id: UUID(), name: "Orc", isHighlighted: true, healthPercent: 0.4)

        for saved in [ExportController.savedGamePins(of: [pin], sources: [:]), GameController.libraryPins(of: [pin], sources: [:])] {
            #expect(saved.first?.healthPercent == nil)
            #expect(saved.first?.isHighlighted == false)
        }
    }

    @Test("The memory-only map id of a pin is not part of what players see (§5.43)")
    func liveStateIgnoresMemoryOnlyMapId() {
        let pin = MapPinModel(id: UUID(), name: "Orc", location: CGPoint(x: 150, y: 150))
        var moved = pin
        moved.mapId = UUID()
        let room = MapEntryModel(id: UUID(), name: "Hall", content: "", coordinates: square, isShown: true)

        let before = GameController.pinsVisibleToPlayers(in: MapModel(id: UUID(), name: "Keep", entries: [room], mapPins: [pin]))
        let after = GameController.pinsVisibleToPlayers(in: MapModel(id: UUID(), name: "Keep", entries: [room], mapPins: [moved]))

        #expect(before == after)
    }
}

@MainActor
@Suite("Code audit 30 – Map links")
struct CodeAudit30MapLinkTests {
    @Test("A pin photo is registered as a link from the map, not from a value item (§5.41)")
    func pinPhotoLinkComesFromTheMap() {
        let photoId = UUID()
        let old = MapModel(id: UUID(), name: "Dungeon", entries: [], mapPins: [])
        let new = MapModel(id: old.id, name: "Dungeon", entries: [], mapPins: [MapPinModel(id: UUID(), name: "Ogre", photoId: photoId)])

        let changes = new.changedLinkRegisterModels(oldValue: old)

        #expect(changes.added.map(\.source.typeId) == [.map])
        #expect(changes.added.map(\.destination.itemId) == [photoId])
        #expect(old.changedLinkRegisterModels(oldValue: new).removed.map(\.source.typeId) == [.map])
    }
}

#endif
