// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

@Suite("Flashlight mode")
struct MapFlashlightTests {
    /// 10 units to the meter: a torch reaches 50.
    private let canvas = CGSize(width: 200, height: 100)

    private func box(_ type: MapRoomType, _ x: Double, _ y: Double, _ width: Double, _ height: Double, isShown: Bool = false) -> MapEntryModel {
        MapEntryModel(
            id: UUID(), name: "", content: "",
            coordinates: [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y), CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)],
            roomType: type, isShown: isShown
        )
    }

    /// A wall from top to bottom between x 98 and 102.
    private var wall: MapEntryModel { box(.wall, 98, 0, 4, 100) }

    private func pin(_ x: Double, _ y: Double, isPlayer: Bool = true, light: Double? = nil) -> MapPinModel {
        MapPinModel(id: UUID(), name: "", location: CGPoint(x: x, y: y), isPlayer: isPlayer, lightRadius: light)
    }

    private func lighting(_ entries: [MapEntryModel], _ pins: [MapPinModel], walls: [MapWallModel] = []) -> MapLighting {
        MapLighting(entries: entries, walls: walls, pins: pins, canvas: canvas, pixelsPerMeter: 10)
    }

    @Test("A player carries a torch of 5 meters unless another light is picked")
    func defaultLight() {
        #expect(pin(0, 0).lightMeters == 5)
        #expect(pin(0, 0, isPlayer: false).lightMeters == 0)
        #expect(pin(0, 0, isPlayer: false, light: 10).lightMeters == 10)
        #expect(pin(0, 0, light: 0).lightMeters == 0)
    }

    @Test("Picking a light in the pin's menu sets it, and picking the one it carries changes nothing")
    func pickedLight() {
        var torchBearer = pin(0, 0)
        #expect(!torchBearer.canApply(.light(.torch)))

        torchBearer.apply(.light(.beacon))
        #expect(torchBearer.lightMeters == 20)

        torchBearer.apply(.light(.none))
        #expect(torchBearer.lightMeters == 0)
    }

    @Test("The light falls off along a curve: full near the pin, nothing at the radius")
    func falloff() {
        let values = stride(from: 0.0, through: 1.0, by: 0.05).map(MapLighting.brightness(at:))
        #expect(values.first == 1)
        #expect(values.last == 0)
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 >= $1 })
        #expect(MapLighting.brightness(at: 0.5) > 0.3 && MapLighting.brightness(at: 0.5) < 0.8)
    }

    @Test("Light reaches as far as its radius and stops at a wall")
    func stopsAtWalls() {
        let open = lighting([], [pin(70, 50)])
        #expect(open.isLit(CGPoint(x: 115, y: 50)))
        #expect(!open.isLit(CGPoint(x: 125, y: 50)))

        let walled = lighting([wall], [pin(70, 50)])
        #expect(walled.isLit(CGPoint(x: 90, y: 50)))
        // The face of the wall is seen, what lies behind it is not.
        #expect(walled.isLit(CGPoint(x: 99, y: 50)))
        #expect(!walled.isLit(CGPoint(x: 110, y: 50)))
    }

    @Test("A closed door stops the light, an open door and a window let it through, also in a wall")
    func openings() {
        let target = CGPoint(x: 110, y: 50)
        let closed = lighting([wall, box(.door, 98, 40, 4, 20)], [pin(70, 50)])
        #expect(!closed.isLit(target))
        let open = lighting([wall, box(.door, 98, 40, 4, 20, isShown: true)], [pin(70, 50)])
        #expect(open.isLit(target))
        // Past the opening the wall still stands.
        #expect(!open.isLit(CGPoint(x: 108, y: 15)))
        let window = lighting([wall, box(.window, 98, 45, 4, 10)], [pin(70, 50)])
        #expect(window.isLit(target))
    }

    @Test("Imported sight lines stop the light, open doors among them do not")
    func sightLines() {
        func line(state: MapWallModel.DoorState, type: MapWallModel.DoorType) -> MapWallModel {
            MapWallModel(sourceIdentifier: "w", start: CGPoint(x: 100, y: 0), end: CGPoint(x: 100, y: 100), doorType: type, doorState: state)
        }
        let target = CGPoint(x: 110, y: 50)
        #expect(!lighting([], [pin(70, 50)], walls: [line(state: .closed, type: .none)]).isLit(target))
        #expect(!lighting([], [pin(70, 50)], walls: [line(state: .closed, type: .door)]).isLit(target))
        #expect(lighting([], [pin(70, 50)], walls: [line(state: .open, type: .door)]).isLit(target))
    }

    @Test("A map with rooms and no drawn walls takes the outlines of the rooms as walls")
    func roomsAsWalls() {
        let rooms = [box(.room, 0, 0, 100, 100), box(.room, 100, 0, 100, 100)]
        #expect(!lighting(rooms, [pin(70, 50)]).isLit(CGPoint(x: 110, y: 50)))
        #expect(lighting(rooms + [box(.door, 97, 40, 6, 20, isShown: true)], [pin(70, 50)]).isLit(CGPoint(x: 110, y: 50)))
    }

    @Test("A pin put a little into a wall still shines")
    func pinInWall() {
        #expect(lighting([wall], [pin(99, 50)]).isLit(CGPoint(x: 80, y: 50)))
    }

    @Test("The outline of a light ends at the wall")
    func outline() throws {
        let lighting = lighting([wall], [pin(70, 50)])
        let outline = lighting.outline(of: try #require(lighting.sources.first))
        #expect(outline.count > 100)
        #expect(outline.allSatisfy { $0.x < 103 })
        #expect(outline.contains { $0.x < 25 })
    }

    @Test("On a hex map a player's pin opens its cell and the ring around it, whatever its light")
    func hexRing() {
        // A row of square cells stands for hex cells: neighbours are the next ones over.
        let cells = (0..<6).map { index in
            MapEntryModel(
                id: UUID(), name: "", content: "",
                coordinates: box(.room, Double(index) * 20, 0, 20, 20).coordinates, isHexGrid: true
            )
        }
        let lighting = lighting(cells, [pin(50, 10, light: 0), pin(110, 10, isPlayer: false, light: 20)])
        #expect(Set(lighting.openCells.map(\.id)) == Set(cells[1...3].map(\.id)))
        #expect(lighting.isLit(CGPoint(x: 70, y: 10)))
        #expect(!lighting.isLit(CGPoint(x: 90, y: 10)))
    }

    @Test("What a player's light passes over stays remembered, a monster's light does not")
    @MainActor
    func memory() {
        let player = pin(30, 50, light: 2)
        let lamp = pin(170, 50, isPlayer: false, light: 2)
        let map = MapModel(id: UUID(), name: "Cellar", width: 200, height: 100, mapPins: [player, lamp], pixelsPerMeter: 10)
        #expect(map.flashlight == nil)
        map.setFlashlight(true)
        #expect(map.flashlight?.isExplored(CGPoint(x: 30, y: 50), canvas: canvas) == true)
        #expect(map.flashlight?.isExplored(CGPoint(x: 170, y: 50), canvas: canvas) == false)
        map.mapPins[0].location = CGPoint(x: 100, y: 50)
        #expect(map.flashlight?.isExplored(CGPoint(x: 30, y: 50), canvas: canvas) == true)
        #expect(map.flashlight?.isExplored(CGPoint(x: 100, y: 50), canvas: canvas) == true)
        #expect(!map.lighting.isLit(CGPoint(x: 30, y: 50)))
    }

    @Test("On a hex map the opened cells are revealed for good")
    @MainActor
    func hexReveal() {
        let cells = (0..<6).map { index in
            MapEntryModel(id: UUID(), name: "", content: "", coordinates: box(.room, Double(index) * 20, 0, 20, 20).coordinates, isHexGrid: true)
        }
        let map = MapModel(id: UUID(), name: "Wild", entries: cells, width: 120, height: 20, mapPins: [pin(10, 10)], pixelsPerMeter: 10)
        map.setFlashlight(true)
        #expect(map.entries.map(\.isShown) == [true, true, false, false, false, false])
        map.mapPins[0].location = CGPoint(x: 70, y: 10)
        #expect(map.entries.map(\.isShown) == [true, true, true, true, true, false])
    }

    @Test("Players see a monster only while light falls on it, and their own pins always")
    @MainActor
    func visibility() {
        let player = pin(70, 50)
        let near = pin(90, 50, isPlayer: false)
        let behind = pin(110, 50, isPlayer: false)
        let dark = pin(190, 10)
        let room = box(.room, 0, 0, 200, 100)
        let map = MapModel(
            id: UUID(), name: "Cellar", entries: [room, wall], width: 200, height: 100,
            mapPins: [player, near, behind, dark], pixelsPerMeter: 10
        )
        // Without the mode the hidden room decides.
        #expect(!map.isPinVisibleToPlayers(near))
        map.setFlashlight(true)
        #expect(map.isPinVisibleToPlayers(near))
        #expect(!map.isPinVisibleToPlayers(behind))
        #expect(map.isPinVisibleToPlayers(dark))
        #expect(map.hiddenPinIds == [behind.id])
        // What is sent to the players follows the same rule.
        #expect(Set(MapSnapshot(map).redactedForNonMaster().mapPins.wrappedValue.map(\.id)) == [player.id, near.id, dark.id])
    }

    @Test("The mode, the memory and a pin's light are kept when a map is encoded")
    @MainActor
    func stored() throws {
        let map = MapModel(id: UUID(), name: "Cellar", width: 200, height: 100, mapPins: [pin(50, 50, light: 10)], pixelsPerMeter: 10)
        map.setFlashlight(true)
        let decoded = try JSONDecoder().decode(MapModel.self, from: JSONEncoder().encode(map))
        #expect(decoded.flashlight == map.flashlight)
        #expect(decoded.mapPins.first?.lightRadius == 10)
        #expect(MapFlashlight(storedData: map.flashlight?.storedData) == map.flashlight)
        // A copy starts with the mode but knows nothing yet.
        let copy = map.duplicate()
        #expect(copy.flashlight?.isOn == true)
        #expect(copy.flashlight?.explored.isEmpty == true)
    }

    @Test("The dark is clear at the pin, partly lifted farther out, dim where seen and solid behind a wall")
    @MainActor
    func picture() throws {
        let map = MapModel(id: UUID(), name: "Cellar", entries: [wall], width: 200, height: 100, mapPins: [pin(30, 50)], pixelsPerMeter: 10)
        #expect(MapDarkness(map: map) == nil)
        map.setFlashlight(true)
        map.mapPins[0].location = CGPoint(x: 70, y: 50)
        let image = try #require(MapDarkness(map: map)?.image())
        let data = try #require(image.dataProvider?.data as Data?)
        func component(_ index: Int, _ x: Double, _ y: Double) -> Int {
            let column = Int(x / 200 * Double(image.width))
            let row = Int(y / 100 * Double(image.height))
            return Int(data[row * image.bytesPerRow + column * 4 + index])
        }
        func alpha(_ x: Double, _ y: Double) -> Int { component(3, x, y) }
        // Next to the torch there is no dark, only its orange-yellow glow.
        #expect(alpha(70, 50) > 60 && alpha(70, 50) < 100)
        #expect(component(0, 70, 50) > component(1, 70, 50) && component(1, 70, 50) > component(2, 70, 50))
        #expect(alpha(70, 80) > 40 && alpha(70, 80) < 200)
        // Where the torch stood before and is not now.
        #expect(alpha(5, 50) > 150 && alpha(5, 50) < 200)
        #expect(alpha(150, 50) == 255)
    }
}
#endif
