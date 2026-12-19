// @copyright André Trettin

import CoreGraphics
import ImageIO
import Foundation
import CoreRPG
import SwiftUI
import Testing
import simd

@testable import MapRPG

@Suite("Room scan layout")
struct RoomScanLayoutTests {
    /// A 4 m x 3 m room whose south wall (z = 0) has a 1 m door in the middle and whose north wall has an opening.
    private func squareRoom(story: Int = 0, originX: Float = 0) -> RoomScanPlan {
        let roomId = UUID()
        let southWall = UUID()
        let northWall = UUID()
        let door = UUID()
        let opening = UUID()
        func corner(_ x: Float, _ z: Float) -> SIMD2<Float> { SIMD2(originX + x, z) }
        return RoomScanPlan(
            rooms: [.init(id: roomId, name: "Hall", story: story, outline: [corner(0, 0), corner(4, 0), corner(4, 3), corner(0, 3)])],
            surfaces: [
                .init(id: southWall, kind: .wall, parentId: nil, start: corner(0, 0), end: corner(4, 0), bottom: 0, top: 2.5),
                .init(id: door, kind: .door, parentId: southWall, start: corner(1.5, 0), end: corner(2.5, 0), bottom: 0, top: 2),
                .init(id: northWall, kind: .wall, parentId: nil, start: corner(0, 3), end: corner(4, 3), bottom: 0, top: 2.5),
                .init(id: opening, kind: .opening, parentId: northWall, start: corner(1, 3), end: corner(2, 3), bottom: 0, top: 2)
            ]
        )
    }

    @Test("A wall with a door becomes two wall pieces and the door")
    func doorCutsTheWall() {
        // Given a room with a door in the south wall.
        let plan = squareRoom()

        // When it is laid out.
        let layout = RoomScanLayout(plan: plan)

        // Then the south wall is cut open for the door.
        let south = layout.pieces.filter { $0.start.y == $0.end.y && $0.start.y == layout.pieces.map(\.start.y).min() }
        #expect(south.filter { $0.kind == .wall }.count == 2)
        #expect(south.filter { $0.kind == .door }.count == 1)
        let door = south.first { $0.kind == .door }
        #expect(door.map { abs(abs($0.end.x - $0.start.x) - layout.pixelsPerMeter) < 0.5 } == true)
    }

    @Test("An opening leaves a gap in the wall and no piece of its own")
    func openingLeavesAGap() {
        let layout = RoomScanLayout(plan: squareRoom())

        #expect(layout.pieces.contains { $0.kind == .opening } == false)
        // North wall: 4 m minus the 1 m opening, in two pieces.
        let maxY = layout.pieces.map(\.start.y).max()
        let north = layout.pieces.filter { $0.start.y == maxY && $0.kind == .wall }
        #expect(north.count == 2)
        let length = north.map { abs($0.end.x - $0.start.x) }.reduce(0, +)
        #expect(abs(length - 3 * layout.pixelsPerMeter) < 1)
    }

    @Test("The canvas holds the building and a margin")
    func canvasSize() {
        let layout = RoomScanLayout(plan: squareRoom())

        let ppm = layout.pixelsPerMeter
        #expect(layout.canvasSize.width == ((4 + 2 * RoomScanLayout.margin) * ppm).rounded(.up))
        #expect(layout.canvasSize.height == ((3 + 2 * RoomScanLayout.margin) * ppm).rounded(.up))
        let outline = layout.rooms[0].outline
        #expect(outline.allSatisfy { $0.x >= 0 && $0.y >= 0 && $0.x <= layout.canvasSize.width && $0.y <= layout.canvasSize.height })
    }

    @Test("Rooms of different floors stand beside each other")
    func floorsBesideEachOther() {
        // Given two floors scanned on top of each other.
        let ground = squareRoom(story: 0)
        let upper = squareRoom(story: 1)
        let plan = RoomScanPlan(rooms: ground.rooms + upper.rooms, surfaces: ground.surfaces + upper.surfaces)

        // When they are laid out.
        let layout = RoomScanLayout(plan: plan)

        // Then their outlines do not overlap.
        let first = layout.rooms.first { $0.story == 0 }?.outline ?? []
        let second = layout.rooms.first { $0.story == 1 }?.outline ?? []
        let firstRight = first.map(\.x).max() ?? 0
        let secondLeft = second.map(\.x).min() ?? 0
        #expect(firstRight < secondLeft)
    }

    @Test("A very large building is drawn smaller instead of cut off")
    func largeBuildingIsScaled() {
        let wall = UUID()
        let plan = RoomScanPlan(
            rooms: [],
            surfaces: [.init(id: wall, kind: .wall, parentId: nil, start: SIMD2(0, 0), end: SIMD2(500, 0), bottom: 0, top: 2.5)]
        )

        let layout = RoomScanLayout(plan: plan)

        #expect(layout.canvasSize.width <= RoomScanLayout.maximumPixels)
        #expect(layout.pixelsPerMeter < RoomScanLayout.defaultPixelsPerMeter)
    }

    @Test("A floor without an outline gets the hull of its walls")
    func convexHull() {
        let points: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(4, 0), SIMD2(4, 3), SIMD2(0, 3), SIMD2(2, 1.5)]

        let hull = RoomScanGeometry.convexHull(points)

        #expect(hull.count == 4)
        #expect(hull.contains(SIMD2(2, 1.5)) == false)
    }

    @Test("A point on the floor is inside its outline, one beyond the tolerance is not")
    func containment() {
        let outline: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(4, 0), SIMD2(4, 3), SIMD2(0, 3)]

        #expect(RoomScanGeometry.contains(outline, point: SIMD2(2, 1)))
        #expect(RoomScanGeometry.contains(outline, point: SIMD2(2, -0.1), tolerance: 0.3))
        #expect(RoomScanGeometry.contains(outline, point: SIMD2(2, -1), tolerance: 0.3) == false)
    }
}

@MainActor
@Suite("Room scan map content")
struct RoomScanMapContentTests {
    private func plan() -> RoomScanPlan {
        let wall = UUID()
        func line(_ kind: RoomScanPlan.SurfaceKind, _ id: UUID, from: Float, to: Float, parent: UUID? = nil) -> RoomScanPlan.Surface {
            .init(id: id, kind: kind, parentId: parent, start: SIMD2(from, 0), end: SIMD2(to, 0), bottom: 0, top: 2.4)
        }
        return RoomScanPlan(
            rooms: [.init(id: UUID(), name: "", story: 0, outline: [SIMD2(0, 0), SIMD2(5, 0), SIMD2(5, 4), SIMD2(0, 4)])],
            surfaces: [
                line(.wall, wall, from: 0, to: 5),
                line(.door, UUID(), from: 1, to: 2, parent: wall),
                line(.window, UUID(), from: 3, to: 4, parent: wall)
            ]
        )
    }

    @Test("Doors become door walls and windows let the view through")
    func wallsCarryDoorsAndWindows() {
        let walls = RoomScanLayout(plan: plan()).mapWalls()

        #expect(walls.filter { $0.doorType == .door }.count == 1)
        #expect(walls.filter { $0.doorType == .door }.allSatisfy { $0.doorState == .closed })
        let windows = walls.filter { $0.doorType == .none && $0.sightRestriction == .none }
        #expect(windows.count == 1)
        // The wall is left in three pieces: before the door, between door and window, after the window.
        #expect(walls.filter { $0.sightRestriction == .normal && $0.doorType == .none }.count == 3)
        #expect(walls.allSatisfy { abs(($0.maximumElevation ?? 0) - 2.4) < 0.001 })
    }

    @Test("The same scan gives the same wall ids")
    func wallIdsAreStable() {
        let plan = plan()

        let first = RoomScanLayout(plan: plan).mapWalls().map(\.id)
        let second = RoomScanLayout(plan: plan).mapWalls().map(\.id)

        #expect(first == second)
        #expect(Set(first).count == first.count)
    }

    @Test("Rooms are named by their number and start hidden")
    func roomsAreNamedAndHidden() {
        let rooms = RoomScanLayout(plan: plan()).mapEntries().filter(\.isRoom)

        #expect(rooms.count == 1)
        #expect(rooms[0].name.contains("1"))
        #expect(rooms[0].isShown == false)
        #expect(rooms[0].coordinates.count == 4)
    }

    @Test("The scan becomes rooms, walls and doors with coordinates, the room first")
    func scanBecomesTypedEntries() {
        let layout = RoomScanLayout(plan: plan())

        let entries = layout.mapEntries()

        // The wall is left in three pieces beside the door and the window.
        #expect(entries.map(\.roomType) == [.room, .wall, .door, .wall, .window, .wall])
        #expect(entries.allSatisfy { $0.coordinates.count >= 3 })
        #expect(entries.allSatisfy { !$0.isShown && !$0.isHexGrid })
        #expect(Set(entries.map(\.id)).count == entries.count)
    }

    @Test("A wall or door is a thin rectangle along the scanned line")
    func structureIsAThinRectangle() throws {
        let layout = RoomScanLayout(plan: plan())
        let door = try #require(layout.mapEntries().first { $0.roomType == .door })
        let piece = try #require(layout.pieces.first { $0.kind == .door })

        let box = try #require(door.coordinates.bounds)
        let thickness = RoomScanLayout.structureThickness * layout.pixelsPerMeter
        // A horizontal door of a meter: a meter long, as thick as a wall, centered on the line.
        #expect(abs(box.width - abs(piece.end.x - piece.start.x)) < 0.001)
        #expect(abs(box.height - thickness) < 0.001)
        #expect(abs(box.midY - piece.start.y) < 0.001)
        #expect(layout.polygon(of: .init(id: UUID(), kind: .wall, start: .zero, end: .zero, bottom: 0, top: 1, floor: 0)).isEmpty)
    }

    @Test("Walls and doors start hidden in the list and are no rooms")
    func structuresAreGroupHiddenNonRooms() {
        let entries = RoomScanLayout(plan: plan()).mapEntries()

        for entry in entries where entry.roomType != .room {
            #expect(!entry.isRoom)
            #expect(entry.isStructure)
            #expect(entry.displayState == DisplayStateMask.groupHidden.rawValue)
        }
        #expect(entries.filter(\.isRoom).map(\.displayState) == [0])
    }

    @Test("Walls and doors survive the saving of the map and stay out of the room list")
    func structuresAreKeptButNotListed() throws {
        let entries = RoomScanLayout(plan: plan()).mapEntries()
        let model = MapModel(id: UUID(), name: "Scan", entries: entries)

        let decoded = try JSONDecoder().decode(MapModel.self, from: JSONEncoder().encode(model))

        #expect(decoded.entries.map(\.roomType) == entries.map(\.roomType))
        #expect(decoded.entries.filter(\.isRoom).count == 1)
        // A hidden wall does not hide a pin that stands on it.
        var pin = MapPinModel.empty(UUID())
        pin.isShown = true
        let wall = try #require(decoded.entries.first { $0.roomType == .wall })
        let wallBox = try #require(wall.coordinates.bounds)
        pin.location = CGPoint(x: wallBox.midX, y: wallBox.midY)
        #expect(pin.isVisibleToPlayers(hiddenBy: [wall]))
    }

    @Test("The floor plan picture has the size of the canvas")
    func pictureMatchesTheCanvas() throws {
        let layout = RoomScanLayout(plan: plan())

        let data = try #require(RoomScanImageRenderer.pngData(of: layout))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect((properties[kCGImagePropertyPixelWidth] as? Int) == Int(layout.canvasSize.width))
        #expect((properties[kCGImagePropertyPixelHeight] as? Int) == Int(layout.canvasSize.height))
    }

    @Test("The 3D object of a scanned map survives the snapshot and the wire format")
    func sceneObjectIdRoundTrips() throws {
        let objectId = UUID()
        let model = MapModel(id: UUID(), name: "Scan", sceneObjectId: objectId)

        let snapshot = MapSnapshot(model)
        #expect(snapshot.sceneObjectId == objectId)
        #expect(snapshot.makeModel().sceneObjectId == objectId)

        let data = try JSONEncoder().encode(model)
        let decoded = try JSONDecoder().decode(MapModel.self, from: data)
        #expect(decoded.sceneObjectId == objectId)
        #expect(decoded.copy().sceneObjectId == objectId)

        // A map from before the field was added has none.
        let plain = try JSONDecoder().decode(MapModel.self, from: JSONEncoder().encode(MapModel(id: UUID(), name: "Plain")))
        #expect(plain.sceneObjectId == nil)
    }
}

@Suite("Map 3D scene toggle")
@MainActor
struct MapSceneToggleTests {
    private func makeEditSession(sceneObjectId: UUID?) -> (MapEditorSession, MapEditController) {
        let map = MapModel(id: MapModel.previewId, name: "Scan", width: 600, height: 400, sceneObjectId: sceneObjectId)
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
        return (session, controller)
    }

    @Test("The editor's working copy keeps the scanned scene")
    func workingCopyKeepsTheScene() {
        let objectId = UUID()
        let (session, _) = makeEditSession(sceneObjectId: objectId)

        #expect(session.workingCopy?.sceneObjectId == objectId)
    }

    @Test("Toggling covers the canvas with the scene and back")
    func toggleCoversAndUncovers() {
        let (session, controller) = makeEditSession(sceneObjectId: UUID())
        #expect(!session.isCanvasCovered)

        controller.toggleScene(editorModel: session)
        #expect(session.isSceneShown)
        #expect(session.isCanvasCovered)

        controller.toggleScene(editorModel: session)
        #expect(!session.isSceneShown)
        #expect(!session.isCanvasCovered)
    }

    @Test("The scene and the table preview give way to each other")
    func sceneAndTablePreviewAreExclusive() {
        let (session, controller) = makeEditSession(sceneObjectId: UUID())

        controller.toggleTablePreview(editorModel: session)
        #expect(session.isTablePreview)

        controller.toggleScene(editorModel: session)
        #expect(session.isSceneShown)
        #expect(!session.isTablePreview)

        controller.toggleTablePreview(editorModel: session)
        #expect(session.isTablePreview)
        #expect(!session.isSceneShown)
    }
}

@Suite("Map scene on the table")
@MainActor
struct MapSceneOnTableTests {
    @Test("Whether the building is on the table survives the snapshot and the wire format")
    func flagRoundTrips() throws {
        let model = MapModel(id: UUID(), name: "Scan", sceneObjectId: UUID(), isSceneOnTable: true)

        let snapshot = MapSnapshot(model)
        #expect(snapshot.isSceneOnTable)
        #expect(snapshot.makeModel().isSceneOnTable)

        let decoded = try JSONDecoder().decode(MapModel.self, from: JSONEncoder().encode(model))
        #expect(decoded.isSceneOnTable)
        #expect(decoded.copy().isSceneOnTable)
        let decodedSnapshot = try JSONDecoder().decode(MapSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(decodedSnapshot.isSceneOnTable)
    }

    @Test("A map without the flag encodes as before and reads as off")
    func flagIsOmittedWhenOff() throws {
        let model = MapModel(id: UUID(), name: "Plain")

        let json = try #require(String(data: JSONEncoder().encode(model), encoding: .utf8))
        #expect(!json.contains("isSceneOnTable"))
        let snapshotJson = try #require(String(data: JSONEncoder().encode(MapSnapshot(model)), encoding: .utf8))
        #expect(!snapshotJson.contains("isSceneOnTable"))
        #expect(!(try JSONDecoder().decode(MapModel.self, from: JSONEncoder().encode(model))).isSceneOnTable)
    }

    @Test("Switching the building on changes the content version, a map without one keeps it")
    func contentVersionFollowsTheScene() {
        let plain = MapModel(id: MapModel.previewId, name: "Plain")
        let sceneId = UUID()
        let off = MapModel(id: MapModel.previewId, name: "Plain", sceneObjectId: sceneId)
        let on = MapModel(id: MapModel.previewId, name: "Plain", sceneObjectId: sceneId, isSceneOnTable: true)

        let versions = Set([plain, off, on].map { MapUpdatePayload.contentVersion(of: $0) })
        #expect(versions.count == 3)
        // A copy of the same map has the same version.
        #expect(MapUpdatePayload.contentVersion(of: plain) == MapUpdatePayload.contentVersion(of: plain.copy()))
    }

    @Test("The game master can only put a building on the table that the map has")
    func toggleNeedsAScene() throws {
        let withScene = MapModel(id: MapModel.previewId, name: "Scan", width: 600, height: 400, sceneObjectId: UUID())
        let root = MapRootModel.previewFixture(models: [withScene])

        #expect(!root.isSceneOnTable(mapId: withScene.id))
        #expect(root.toggleSceneOnTable(itemId: withScene.id))
        #expect(root.isSceneOnTable(mapId: withScene.id))
        #expect(root.toggleSceneOnTable(itemId: withScene.id))
        #expect(!root.isSceneOnTable(mapId: withScene.id))

        let plain = MapModel(id: UUID(), name: "Plain", width: 600, height: 400)
        let plainRoot = MapRootModel.previewFixture(models: [plain])
        #expect(!plainRoot.toggleSceneOnTable(itemId: plain.id))
        #expect(!plainRoot.isSceneOnTable(mapId: plain.id))
    }

    @Test("A map's merge and the undo of an edit carry the flag")
    func mergeAndEditCarryTheFlag() {
        let sceneId = UUID()
        let base = MapModel(id: UUID(), name: "Scan", sceneObjectId: sceneId)
        let switchedOn = MapModel(id: base.id, name: "Scan", sceneObjectId: sceneId, isSceneOnTable: true)

        #expect(!base.isSame(switchedOn))
        #expect(base.merge(switchedOn).isSceneOnTable)
    }
}
