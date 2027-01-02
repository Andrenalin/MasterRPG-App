// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

@MainActor
struct MapEntryModelTests {
    func setUp() async throws -> MapEntryModel {
        MapEntryModel(
            id: UUID(),
            name: "My Name",
            content: "My Descr",
            coordinates: [CGPoint(x: 1, y: 2)],
            isShown: true,
            focused: true,
            displayState: 3
        )
    }

    @Test("The thumbnail crop has 25 points of margin on every side; rect keeps its geometry")
    func rectAndThumbnailRect() async throws {
        var sut = try await setUp()
        sut.coordinates = [CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 160)]
        let rect = sut.rect
        let thumbnail = sut.thumbnailRect

        // The two share the origin; only the thumbnail also grows on the far sides.
        #expect(thumbnail.origin == rect.origin)
        #expect(thumbnail.width == rect.width + 25)
        #expect(thumbnail.height == rect.height + 25)
        #expect(thumbnail.maxX == rect.maxX + 25)
        #expect(thumbnail.maxY == rect.maxY + 25)
    }

    @Test func assignAndDuplicate() async throws {
        let sut = try await setUp()
        let a = sut
        #expect(a == sut)

        let d = sut.duplicate()
        #expect(d.id != a.id)
        #expect(d.name == a.name)
        #expect(d.content == a.content)
        #expect(d.coordinates == a.coordinates)
        #expect(d.isShown == a.isShown)
        #expect(d.focused == a.focused)
        #expect(d.displayState == a.displayState)
    }

    @Test func ChangeValues() async throws {
        var sut = try await setUp()
        var a = sut
        #expect(sut.isSame(a) == true)

        a.name = "Good"
        #expect(sut.isSame(a) == false)

        sut.content = "My Content"
        sut.name = "Better"
        a.content = "Take this"
        sut.coordinates = [CGPoint(x: 2, y: 4), CGPoint(x: 0, y: 8)]
        sut.isShown = false
        a.isShown = false
        a.displayState = 100

        let m1 = a.merge(sut)
        #expect(m1.id == a.id)
        #expect(m1.name == sut.name)
        #expect(m1.content == a.content)
        #expect(m1.coordinates == sut.coordinates)
        #expect(m1.isShown == sut.isShown)
        #expect(m1.focused != sut.focused)
        #expect(m1.displayState != sut.displayState)

        let m2 = sut.merge(a)
        #expect(m2.id == sut.id)
        #expect(m2.name == sut.name)
        #expect(m2.content == a.content)
        #expect(m2.coordinates == sut.coordinates)
        #expect(m2.isShown == a.isShown)
        #expect(m2.focused != a.focused)
        #expect(m2.displayState != a.displayState)

        #expect(sut.isSame(a) == false)
        #expect(m1.isSame(m2) == true)
    }

    @Test func mapSpecificDifferencesAreDetected() {
        // Given
        let existing = MapEntryModel.fixture(
            id: .fixture1,
            name: "Shared name",
            content: "Shared content",
            coordinates: [CGPoint(x: 0, y: 0)],
            isHexGrid: false,
            isShown: false
        )
        var coordinatesChanged = existing
        coordinatesChanged.coordinates = [CGPoint(x: 1, y: 0)]
        var hexGridChanged = existing
        hexGridChanged.isHexGrid = true
        var visibilityChanged = existing
        visibilityChanged.isShown = true

        var typeChanged = existing
        typeChanged.roomType = .wall

        // When / Then
        for changed in [coordinatesChanged, hexGridChanged, visibilityChanged, typeChanged] {
            #expect(existing.name == changed.name)
            #expect(existing.content == changed.content)
            #expect(!existing.isSame(changed))
        }
    }

    // MARK: - Room type

    private static let wallPolygon = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 10), CGPoint(x: 0, y: 10)]

    @Test("An entry is a room by default, and only a room is a room")
    func roomTypeDefaultAndRoom() {
        #expect(MapEntryModel.fixture().roomType == .room)
        #expect(MapEntryModel.fixture().isRoom)
        #expect(!MapEntryModel.fixture(roomType: .wall).isRoom)
        #expect(!MapEntryModel.fixture(roomType: .door).isRoom)
        #expect(!MapEntryModel.fixture(isHexGrid: true).isRoom)
        #expect(MapRoomType.allCases.map(\.rawValue) == [0, 1, 2, 3, 4, 5, 6, 7, 8], "the raw values are stored, never renumber them")
    }

    @Test("A fill is no room and no structure; only the players see it, and nothing reveals it")
    func fillIsFogForPlayersOnly() {
        let fill = MapEntryModel.fixture(coordinates: Self.wallPolygon, roomType: .fill)
        #expect(fill.isFill)
        #expect(!fill.isRoom)
        #expect(!fill.isStructure)
        #expect(!fill.isVisibleToGameMaster)
        #expect(MapEntryModel.fixture().isVisibleToGameMaster)

        var entries = [fill, MapEntryModel.fixture(coordinates: Self.wallPolygon)]
        MapModel.toggle(fill.id, in: &entries)
        #expect(!entries[0].isShown, "a fill stays hidden")
        MapModel.toggle(entries[1].id, in: &entries)
        #expect(entries[1].isShown, "a room can still be revealed")
    }

    @Test("The hex grid flag and the room type always agree")
    func hexGridFlagFollowsRoomType() {
        #expect(MapEntryModel.fixture(isHexGrid: true).roomType == .hexGrid)
        #expect(MapEntryModel.fixture(roomType: .hexGrid).isHexGrid)
        #expect(!MapEntryModel.fixture(roomType: .wall).isHexGrid)

        var entry = MapEntryModel.fixture()
        entry.isHexGrid = true
        #expect(entry.roomType == .hexGrid)
        entry.isHexGrid = false
        #expect(entry.roomType == .room)
        entry.roomType = .door
        entry.isHexGrid = false
        #expect(entry.roomType == .door, "clearing the flag leaves another type alone")
    }

    @Test("A wall or door and the hex cells start hidden in the entry list, a room does not")
    func nonRoomsStartGroupHidden() {
        func state(_ type: MapRoomType) -> Int {
            MapEntryModel(
                id: UUID(),
                name: CRDT(string: "", defaultValue: ""),
                content: CRDT(string: "", defaultValue: ""),
                coordinates: CRDTDataUpdate(wrappedValue: [], update: CRDT(string: "", defaultValue: UUID())),
                isHexGrid: false,
                roomType: type,
                isShown: false
            ).displayState
        }
        #expect(state(.room) == 0)
        for type in [MapRoomType.hexGrid, .wall, .door, .window, .fill] {
            #expect(state(type) == DisplayStateMask.groupHidden.rawValue)
        }
    }

    @Test("A wall and a door survive encoding and the merge, and duplicating keeps the type")
    func roomTypeRoundTrip() throws {
        for type in [MapRoomType.wall, .door, .window, .hexGrid, .fill] {
            let entry = MapEntryModel.fixture(coordinates: Self.wallPolygon, roomType: type)

            let decoded = try JSONDecoder().decode(MapEntryModel.self, from: JSONEncoder().encode(entry))
            #expect(decoded.roomType == type)
            #expect(decoded == entry)
            #expect(entry.duplicate().roomType == type)
            #expect(entry.merge(entry).roomType == type)
            #expect(MapEntryModel.fixture(id: entry.id).merge(entry).roomType == type, "the other side's type wins, like the hex flag did")
        }
    }

    @Test("An entry stored before the room type has only the flag and decodes with the type from it")
    func roomTypeKeyIsOptionalWhenDecoding() throws {
        for isHexGrid in [false, true] {
            let entry = MapEntryModel.fixture(coordinates: Self.wallPolygon, isHexGrid: isHexGrid)
            var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])
            object.removeValue(forKey: "roomType")

            let decoded = try JSONDecoder().decode(MapEntryModel.self, from: JSONSerialization.data(withJSONObject: object))

            #expect(decoded.roomType == (isHexGrid ? .hexGrid : .room))
            #expect(decoded.id == entry.id)
            #expect(decoded.coordinates == entry.coordinates)
        }
    }

    @Test("The hex grid flag wins over a stored room type, and an unknown type reads as a room")
    func flagWinsAndUnknownTypeIsRoom() throws {
        let entry = MapEntryModel.fixture(coordinates: Self.wallPolygon, roomType: .wall)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])

        object["isHexGrid"] = true
        let flagged = try JSONDecoder().decode(MapEntryModel.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(flagged.roomType == .hexGrid)

        object["isHexGrid"] = false
        object["roomType"] = 99
        let unknown = try JSONDecoder().decode(MapEntryModel.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(unknown.roomType == .room)
    }

    @Test("Walls, doors, windows and furniture are structures, rooms and hex cells are not")
    func structuresAreWallsDoorsWindowsAndFurniture() {
        #expect(MapRoomType.allCases.filter { MapEntryModel.fixture(roomType: $0).isStructure } == [.wall, .door, .window, .furniture])
    }

    @Test("The texture photo of a structure survives encoding, merging, duplicating and the comparison")
    func textureRoundTrip() throws {
        let photoId = UUID()
        let wall = MapEntryModel.fixture(coordinates: Self.wallPolygon, roomType: .wall, textureId: photoId)

        let decoded = try JSONDecoder().decode(MapEntryModel.self, from: JSONEncoder().encode(wall))
        #expect(decoded.textureId == photoId)
        #expect(decoded == wall)
        #expect(wall.duplicate().textureId == photoId)
        #expect(MapEntryModel.fixture(id: wall.id, roomType: .wall).merge(wall).textureId == photoId, "the other side's texture wins")
        #expect(wall.merge(MapEntryModel.fixture(id: wall.id, roomType: .wall)).textureId == nil, "removing a texture is merged too")
        #expect(!wall.isSame(MapEntryModel.fixture(id: wall.id, coordinates: Self.wallPolygon, roomType: .wall)))
    }

    @Test("An entry without a texture writes no key and an old entry decodes without one")
    func textureKeyIsOptional() throws {
        let plain = MapEntryModel.fixture(coordinates: Self.wallPolygon, roomType: .wall)

        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])

        #expect(object["textureId"] == nil)
        #expect(try JSONDecoder().decode(MapEntryModel.self, from: JSONSerialization.data(withJSONObject: object)).textureId == nil)
    }

    @Test("A wall that is not revealed does not hide the pins standing on it")
    func wallDoesNotHidePins() {
        let wall = MapEntryModel.fixture(coordinates: Self.wallPolygon, roomType: .wall, isShown: false)
        let hiddenRoom = MapEntryModel.fixture(coordinates: Self.wallPolygon, isShown: false)
        var pin = MapPinModel.empty(UUID())
        pin.isShown = true
        pin.location = CGPoint(x: 50, y: 5)

        #expect(pin.isVisibleToPlayers(hiddenBy: [wall]))
        #expect(!pin.isVisibleToPlayers(hiddenBy: [hiddenRoom]))
    }

    @Test("The default room of a map is a room, never a wall or a door")
    func defaultRoomSkipsWallsAndDoors() {
        let wall = MapEntryModel.fixture(coordinates: Self.wallPolygon, roomType: .wall, isShown: true)
        let door = MapEntryModel.fixture(coordinates: Self.wallPolygon, roomType: .door, isShown: true)
        let room = MapEntryModel.fixture(coordinates: Self.wallPolygon, isShown: false)

        #expect(MapPinPlacement.defaultRoom(in: [wall, door, room])?.id == room.id)
        #expect(MapPinPlacement.defaultRoom(in: [wall, door]) == nil)
    }
}
#endif
