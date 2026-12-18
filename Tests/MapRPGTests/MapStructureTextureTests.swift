// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

@Suite("Map structure textures")
struct MapStructureTextureTests {
    /// A wall of 100 x 10 along the x axis, the way a room scan lays one out: start side first.
    private static let wall = [CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 10), CGPoint(x: 110, y: 20), CGPoint(x: 10, y: 20)]

    @Test("A tap on a structure or near it hits it, a tap far away does not")
    func hitTestUsesATolerance() {
        let wall = MapEntryModel.fixture(coordinates: Self.wall, roomType: .wall)

        #expect(MapStructureHitTest.structureId(at: CGPoint(x: 50, y: 15), in: [wall], tolerance: 0) == wall.id)
        #expect(MapStructureHitTest.structureId(at: CGPoint(x: 50, y: 30), in: [wall], tolerance: 5) == nil)
        #expect(MapStructureHitTest.structureId(at: CGPoint(x: 50, y: 30), in: [wall], tolerance: 10) == wall.id)
        #expect(MapStructureHitTest.structureId(at: CGPoint(x: 300, y: 300), in: [wall], tolerance: 10) == nil)
    }

    @Test("The nearest structure wins, the later one when equal, and rooms never count")
    func hitTestPicksTheNearest() {
        let wall = MapEntryModel.fixture(coordinates: Self.wall, roomType: .wall)
        let door = MapEntryModel.fixture(
            coordinates: [CGPoint(x: 10, y: 22), CGPoint(x: 110, y: 22), CGPoint(x: 110, y: 32), CGPoint(x: 10, y: 32)],
            roomType: .door
        )
        let room = MapEntryModel.fixture(coordinates: [CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 200), CGPoint(x: 0, y: 200)])

        #expect(MapStructureHitTest.structureId(at: CGPoint(x: 50, y: 20.5), in: [room, wall, door], tolerance: 5) == wall.id)
        #expect(MapStructureHitTest.structureId(at: CGPoint(x: 50, y: 25), in: [room, wall, door], tolerance: 5) == door.id)
        #expect(MapStructureHitTest.structureId(at: CGPoint(x: 50, y: 15), in: [room], tolerance: 5) == nil)
        // Inside both: the one drawn later.
        let overlapping = MapEntryModel.fixture(coordinates: Self.wall, roomType: .window)
        #expect(MapStructureHitTest.structureId(at: CGPoint(x: 50, y: 15), in: [wall, overlapping], tolerance: 0) == overlapping.id)
    }

    @Test("Only the textures of walls, doors and windows are loaded")
    @MainActor
    func textureIdsOfStructures() {
        let wallTexture = UUID()
        let doorTexture = UUID()
        let entries = [
            MapEntryModel.fixture(roomType: .wall, textureId: wallTexture),
            MapEntryModel.fixture(roomType: .door, textureId: doorTexture),
            MapEntryModel.fixture(roomType: .window),
            MapEntryModel.fixture(roomType: .wall, textureId: wallTexture),
            MapEntryModel.fixture(textureId: UUID())
        ]

        #expect(MapStructureTextureStore.textureIds(of: entries) == [wallTexture, doorTexture])
    }

    @Test("A new texture or height changes the content version a player is sent, a map without them keeps it")
    @MainActor
    func contentVersionFollowsTheTextureAndHeight() {
        let wall = MapEntryModel.fixture(id: UUID(), coordinates: Self.wall, roomType: .wall)
        var textured = wall
        textured.textureId = UUID()
        var higher = wall
        higher.standingHeight = 40
        let plain = MapModel(id: MapModel.previewId, name: "Scan", entries: [wall])
        let withTexture = MapModel(id: MapModel.previewId, name: "Scan", entries: [textured])
        let withHeight = MapModel(id: MapModel.previewId, name: "Scan", entries: [higher])

        #expect(MapUpdatePayload.contentVersion(of: plain) != MapUpdatePayload.contentVersion(of: withTexture))
        #expect(MapUpdatePayload.contentVersion(of: plain) != MapUpdatePayload.contentVersion(of: withHeight))
        #expect(MapUpdatePayload.contentVersion(of: plain) == MapUpdatePayload.contentVersion(of: plain.copy()))
    }

    @Test("A picture's aspect is its width over its height")
    func aspectOfAPicture() throws {
        let context = try #require(CGContext(
            data: nil, width: 6, height: 3, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let image = try #require(context.makeImage())

        #expect(MapStructureTexture.aspect(of: image) == 2)
    }

    @Test("A structure without a height of its own stands as high as its type does, and a step changes it by a quarter")
    func heights() {
        let canvas = CGSize(width: 3000, height: 1500)
        let wall = MapEntryModel.fixture(roomType: .wall)
        let door = MapEntryModel.fixture(roomType: .door)
        var tall = MapEntryModel.fixture(roomType: .window)
        tall.standingHeight = 100

        #expect(MapStructureShape.height(of: wall, forCanvas: canvas) == 320)
        #expect(MapStructureShape.height(of: door, forCanvas: canvas) == 260)
        #expect(MapStructureShape.height(of: tall, forCanvas: canvas) == 100)
        #expect(100 * MapStructureShape.heightStep == 125)
    }
}
#endif
