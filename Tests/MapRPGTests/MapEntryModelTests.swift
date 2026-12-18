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

        var wallChanged = existing
        wallChanged.isWall = true

        // When / Then
        for changed in [coordinatesChanged, hexGridChanged, visibilityChanged, wallChanged] {
            #expect(existing.name == changed.name)
            #expect(existing.content == changed.content)
            #expect(!existing.isSame(changed))
        }
    }

    // MARK: - Walls

    private static let wallPolygon = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 10), CGPoint(x: 0, y: 10)]

    @Test("An entry is no wall by default, and only a plain entry is a room")
    func wallDefaultAndRoom() {
        #expect(!MapEntryModel.fixture().isWall)
        #expect(MapEntryModel.fixture().isRoom)
        #expect(!MapEntryModel.fixture(isWall: true).isRoom)
        #expect(!MapEntryModel.fixture(isHexGrid: true).isRoom)
    }

    @Test("A wall survives encoding and the merge, and duplicating it keeps it a wall")
    func wallRoundTrip() throws {
        let wall = MapEntryModel.fixture(coordinates: Self.wallPolygon, isWall: true)

        let decoded = try JSONDecoder().decode(MapEntryModel.self, from: JSONEncoder().encode(wall))
        #expect(decoded.isWall)
        #expect(decoded == wall)
        #expect(wall.duplicate().isWall)
        #expect(wall.merge(wall).isWall)
        #expect(MapEntryModel.fixture(id: wall.id).merge(wall).isWall, "the other side's flag wins, like the hex flag")
    }

    @Test("An entry stored before walls existed has no key and decodes as no wall")
    func wallKeyIsOptionalWhenDecoding() throws {
        let wall = MapEntryModel.fixture(coordinates: Self.wallPolygon, isWall: true)
        let data = try JSONEncoder().encode(wall)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "isWall")

        let decoded = try JSONDecoder().decode(MapEntryModel.self, from: JSONSerialization.data(withJSONObject: object))

        #expect(!decoded.isWall)
        #expect(decoded.id == wall.id)
        #expect(decoded.coordinates == wall.coordinates)
    }

    @Test("A wall that is not revealed does not hide the pins standing on it")
    func wallDoesNotHidePins() {
        let wall = MapEntryModel.fixture(coordinates: Self.wallPolygon, isWall: true, isShown: false)
        let hiddenRoom = MapEntryModel.fixture(coordinates: Self.wallPolygon, isShown: false)
        var pin = MapPinModel.empty(UUID())
        pin.isShown = true
        pin.location = CGPoint(x: 50, y: 5)

        #expect(pin.isVisibleToPlayers(hiddenBy: [wall]))
        #expect(!pin.isVisibleToPlayers(hiddenBy: [hiddenRoom]))
    }

    @Test("The default room of a map is a room, never a wall")
    func defaultRoomSkipsWalls() {
        let wall = MapEntryModel.fixture(coordinates: Self.wallPolygon, isWall: true, isShown: true)
        let room = MapEntryModel.fixture(coordinates: Self.wallPolygon, isShown: false)

        #expect(MapPinPlacement.defaultRoom(in: [wall, room])?.id == room.id)
        #expect(MapPinPlacement.defaultRoom(in: [wall]) == nil)
    }
}
#endif
