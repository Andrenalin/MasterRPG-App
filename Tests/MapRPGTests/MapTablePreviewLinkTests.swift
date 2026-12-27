// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

/// The editor's 3D table acts on the editor's own working copy: what the game master does there
/// is an editor edit, and what the editor records reaches the table as a new revision.
@MainActor
@Suite("Map editor 3D table link")
struct MapTablePreviewLinkTests {
    @MainActor
    private struct Fixture {
        let session: MapEditorSession
        let controller: MapEditController
        let roomId: UUID
        let doorId: UUID
        let pinId: UUID
        var link: MapTablePreviewLink { session.tableLink }
    }

    private func makeFixture() -> Fixture {
        let roomId = UUID()
        let doorId = UUID()
        let pinId = UUID()
        let room = MapEntryModel(
            id: roomId, name: "Hall", content: "",
            coordinates: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]
        )
        let door = MapEntryModel(
            id: doorId, name: "Door", content: "",
            coordinates: [CGPoint(x: 100, y: 40), CGPoint(x: 110, y: 40), CGPoint(x: 110, y: 60), CGPoint(x: 100, y: 60)],
            roomType: .door
        )
        let pin = MapPinModel(id: pinId, name: "Goblin", location: CGPoint(x: 50, y: 50))
        let map = MapModel(id: UUID(), name: "Dungeon", entries: [room, door], width: 600, height: 400, mapPins: [pin])
        let root = MapRootModel.previewFixture(models: [map])
        let stored = root.editController.itemController.itemSync(for: map.id) ?? map
        let session = MapEditorSession(
            map: stored,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master),
            actions: MapEditorActions()
        )
        let controller = MapEditController(editController: root.editController)
        controller.prepareWorkingCopy(from: stored, editorModel: session)
        session.tableLink.attach(session: session, controller: controller)
        return Fixture(session: session, controller: controller, roomId: roomId, doorId: doorId, pinId: pinId)
    }

    @Test("The link shows the editor's working copy, not a snapshot of it")
    func linkReadsTheWorkingCopy() {
        let fixture = makeFixture()

        #expect(fixture.link.map === fixture.session.workingCopy)
        #expect(fixture.link.mapId == fixture.session.mapId)
    }

    @Test("Showing a room on the table shows it in the working copy and in the 2D canvas")
    func roomToggleLandsInTheEditor() throws {
        let fixture = makeFixture()
        let before = try #require(fixture.link.map?.entries.first { $0.id == fixture.roomId }).isShown

        #expect(fixture.link.toggleEntry(fixture.roomId))

        #expect(fixture.link.map?.entries.first { $0.id == fixture.roomId }?.isShown == !before)
        #expect(fixture.session.entries.entries.first { $0.id == fixture.roomId }?.isShown == !before)
    }

    @Test("Opening a door on the table opens it in the working copy")
    func doorToggleLandsInTheEditor() throws {
        let fixture = makeFixture()
        let before = try #require(fixture.link.map?.entries.first { $0.id == fixture.doorId }).isOpenDoor

        #expect(fixture.link.toggleEntry(fixture.doorId))

        #expect(fixture.link.map?.entries.first { $0.id == fixture.doorId }?.isOpenDoor == !before)
    }

    @Test("An entry the map does not have changes nothing")
    func unknownEntryIsRefused() {
        let fixture = makeFixture()
        let revision = fixture.link.revision

        #expect(!fixture.link.toggleEntry(UUID()))
        #expect(fixture.link.revision == revision)
    }

    @Test("Moving a pin on the table moves it in the working copy and in the 2D canvas")
    func pinMoveLandsInTheEditor() {
        let fixture = makeFixture()
        let target = CGPoint(x: 210, y: 130)

        #expect(fixture.link.movePin(fixture.pinId, to: target))

        #expect(fixture.link.map?.mapPins.first { $0.id == fixture.pinId }?.location == target)
        #expect(fixture.session.pins.pinPointer(for: fixture.pinId)?.location == target)
    }

    @Test("Dropping a pin where it already stands changes nothing")
    func unmovedPinIsNoEdit() {
        let fixture = makeFixture()
        let revision = fixture.link.revision

        #expect(!fixture.link.movePin(fixture.pinId, to: CGPoint(x: 50, y: 50)))
        #expect(fixture.link.revision == revision)
    }

    @Test("The pin menu's visibility, dead and size actions edit the pin in the working copy")
    func pinMenuActionsLandInTheEditor() throws {
        let fixture = makeFixture()
        let original = try #require(fixture.link.map?.mapPins.first)

        #expect(fixture.link.togglePinVisibility(fixture.pinId))
        #expect(fixture.link.toggleDeadPin(fixture.pinId))
        #expect(fixture.link.setPin(.size(.huge), pinId: fixture.pinId))

        let pin = try #require(fixture.link.map?.mapPins.first { $0.id == fixture.pinId })
        #expect(pin.isShown == !original.isShown)
        #expect(pin.isDead == !original.isDead)
        #expect(pin.size == .huge)
    }

    @Test("A pin whose character decides its height cannot be resized")
    func fixedHeightPinIsNotResized() {
        let fixture = makeFixture()
        var pin = fixture.session.pins.pinPointer(for: fixture.pinId)
        pin?.isHeightFixed = true
        if let pin { fixture.session.pins.setPinPointer(updatedPin: pin) }

        #expect(!fixture.link.setPin(.size(.huge), pinId: fixture.pinId))
    }

    @Test("Every edit the table makes, and every edit made in 2D, bumps the revision")
    func editsBumpTheRevision() {
        let fixture = makeFixture()
        let start = fixture.link.revision

        fixture.link.toggleEntry(fixture.roomId)
        let afterTable = fixture.link.revision
        // An edit of the 2D side: the same path the canvas's own room tap takes.
        fixture.controller.toggleRoomVisibility(entryId: fixture.roomId, editorModel: fixture.session)
        let after2D = fixture.link.revision

        #expect(afterTable > start)
        #expect(after2D > afterTable)
    }

    @Test("Undo replaces the working copy and the table is told")
    func undoBumpsTheRevision() {
        let fixture = makeFixture()
        fixture.link.toggleEntry(fixture.roomId)
        let revision = fixture.link.revision

        #expect(fixture.controller.undo(editorModel: fixture.session))

        #expect(fixture.link.revision > revision)
        #expect(fixture.link.map === fixture.session.workingCopy)
    }

    @Test("Switching to the 3D table covers the canvas, and the table starts from the latest canvas state")
    func togglingThePreviewBumpsTheRevision() {
        let fixture = makeFixture()
        let revision = fixture.link.revision

        fixture.controller.toggleTablePreview(editorModel: fixture.session)

        #expect(fixture.session.isTablePreview)
        #expect(fixture.session.isCanvasCovered)
        #expect(fixture.link.revision > revision)

        fixture.controller.toggleTablePreview(editorModel: fixture.session)
        #expect(!fixture.session.isTablePreview)
    }
}
#endif
