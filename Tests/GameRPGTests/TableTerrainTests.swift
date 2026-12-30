// @copyright André Trettin

#if (os(iOS) || os(macOS) || os(visionOS)) && canImport(Testing)
import CoreGraphics
import Foundation
import MapRPG
import Testing
import simd

@testable import GameRPG

@Suite("Relief of a landscape on the table", .tags(.table3D))
struct TableTerrainTests {
    private let canvas = CGSize(width: 200, height: 100)
    private let board = TableStructureMesh.BoardCoordinates(width: 2, depth: 1, topV: 1)

    /// Ground that is high everywhere, with a tree in each half.
    private var plateau: MapTerrain {
        MapTerrain(
            columns: 2, rows: 2, heights: Data([255, 255, 255, 255]), relief: 0.1,
            scenery: [
                MapTerrainScenery(kind: .conifer, x: 0.25, y: 0.5, radius: 0.02),
                MapTerrainScenery(kind: .conifer, x: 0.75, y: 0.5, radius: 0.02)
            ]
        )
    }

    private func half(_ left: CGFloat, isHidden: Bool) -> TableTerrain.Cell {
        TableTerrain.Cell(
            outline: TableTerrain.Outline([
                CGPoint(x: left, y: 0), CGPoint(x: left + 100, y: 0), CGPoint(x: left + 100, y: 100), CGPoint(x: left, y: 100)
            ]),
            isHidden: isHidden
        )
    }

    /// The west half is revealed, the east half hidden.
    private var ground: TableTerrain {
        TableTerrain(terrain: plateau, canvas: canvas, cells: [half(0, isHidden: false), half(100, isHidden: true)])
    }

    @Test("Every village, city and landmark stands up as a model", arguments: MapTerrainScenery.Kind.allCases.filter(\.isPlace))
    func placesStandUp(kind: MapTerrainScenery.Kind) throws {
        var terrain = plateau
        terrain.scenery = [MapTerrainScenery(kind: kind, x: 0.5, y: 0.5, radius: 0.04)]
        let mesh = TableTerrainSceneryMesh.make(
            terrain: TableTerrain(terrain: terrain, canvas: canvas), size: SIMD2(2, 1), metersPerPoint: 0.01
        )

        // On the raised ground, not under it, and around its spot.
        #expect(mesh.positions.allSatisfy { $0.y >= 0.19 && abs($0.x) < 0.2 && abs($0.z) < 0.2 })
        let top = try #require(mesh.positions.map(\.y).max())
        #expect(top > 0.22)
        // The base covers the drawing, which reaches to the sides of the place.
        let radius: Float = 0.08
        #expect(try #require(mesh.positions.map(\.x).max()) > radius * 0.7)
        #expect(try #require(mesh.positions.map(\.x).min()) < -radius * 0.7)
    }

    @Test("Hidden ground is flat")
    func hiddenGroundIsFlat() {
        #expect(ground.height(at: CGPoint(x: 50, y: 50)) == 20)
        #expect(ground.height(at: CGPoint(x: 150, y: 50)) == 0)
        #expect(ground.relief(at: CGPoint(x: 150, y: 50)) == 20)
    }

    @Test("The mesh raises the revealed half only, with sides down to the hidden one and the map's edge")
    func raisesRevealedCells() {
        let mesh = TableTerrainMesh.make(terrain: ground, board: board, metersPerPoint: 0.01)

        #expect(!mesh.ground.isEmpty)
        for position in mesh.ground.positions {
            if position.x < -0.001 {
                #expect(abs(position.y - 0.2) < 0.000_1)
            } else if position.x > 0.001 {
                #expect(position.y == 0)
            }
        }
        // Every triangle of the ground faces up.
        for triangle in 0..<(mesh.ground.indices.count / 3) {
            let a = mesh.ground.positions[Int(mesh.ground.indices[triangle * 3])]
            let b = mesh.ground.positions[Int(mesh.ground.indices[triangle * 3 + 1])]
            let c = mesh.ground.positions[Int(mesh.ground.indices[triangle * 3 + 2])]
            #expect(simd_cross(b - a, c - a).y >= 0)
        }
        // A side stands on the line between the halves.
        #expect(mesh.cliffs.positions.contains { abs($0.x) < 0.001 && $0.y > 0.19 })
        #expect(mesh.cliffs.positions.allSatisfy { $0.x <= 0.001 })
    }

    @Test("Without hex cells the whole ground is raised from squares")
    func raisesWithoutCells() {
        let mesh = TableTerrainMesh.make(
            terrain: TableTerrain(terrain: plateau, canvas: canvas), board: board, metersPerPoint: 0.01
        )

        #expect(!mesh.ground.isEmpty)
        #expect(mesh.ground.positions.allSatisfy { abs($0.y - 0.2) < 0.000_1 })
        #expect(mesh.ground.positions.map(\.x).max() == 1)
        #expect(mesh.ground.positions.map(\.z).min() == -0.5)
    }

    @Test("Nothing stands on hidden ground")
    func hidesScenery() {
        let size = SIMD2<Float>(2, 1)
        let shown = TableTerrainSceneryMesh.make(terrain: ground, size: size, metersPerPoint: 0.01)
        let all = TableTerrainSceneryMesh.make(
            terrain: TableTerrain(terrain: plateau, canvas: canvas), size: size, metersPerPoint: 0.01
        )
        func corners(_ mesh: TableTerrainSceneryMesh) -> [SIMD3<Float>] { mesh.parts.values.flatMap(\.positions) }

        #expect(!corners(shown).isEmpty)
        #expect(corners(shown).allSatisfy { $0.x < 0 })
        #expect(corners(all).count == corners(shown).count * 2)
    }

    @Test("A village's buildings stand on the table, pins on their roofs, and none on hidden ground")
    func buildings() {
        func house(_ x: Double, roof: Double) -> MapTerrainBuilding {
            MapTerrainBuilding(
                x: x, y: 0.5, width: 0.1, depth: 0.06, angle: 0, height: 0.05, roof: roof, wallColor: 0xE2D5B8, roofColor: 0xA8503A
            )
        }
        let terrain = MapTerrain.flat(buildings: [house(0.25, roof: 0.02), house(0.75, roof: 0)])
        let open = TableTerrain(terrain: terrain, canvas: canvas)
        // The east half is a hidden room.
        let half = TableTerrain(
            terrain: terrain, canvas: canvas,
            hiddenRooms: [TableTerrain.Outline([CGPoint(x: 100, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 100), CGPoint(x: 100, y: 100)])]
        )
        let size = SIMD2<Float>(2, 1)
        func corners(_ ground: TableTerrain) -> [SIMD3<Float>] {
            TableTerrainSceneryMesh.make(terrain: ground, size: size, metersPerPoint: 0.01).parts.values.flatMap(\.positions)
        }

        #expect(!corners(half).isEmpty)
        #expect(corners(half).allSatisfy { $0.x < 0 })
        #expect(corners(open).count > corners(half).count)
        // The canvas' longer side is 200: the roof reaches 14 map units, the ground between the houses 0.
        #expect(abs(open.surfaceHeight(at: CGPoint(x: 50, y: 50)) - 14) < 0.000_1)
        #expect(open.surfaceHeight(at: CGPoint(x: 100, y: 50)) == 0)
        #expect(half.surfaceHeight(at: CGPoint(x: 150, y: 50)) == 0)
        #expect(abs(open.highest - 14) < 0.000_1)
    }

    @Test("In the flashlight mode only the lit buildings and scenery stand on the ground, and the lit roof carries a pin")
    func flashlightTerrain() {
        func house(_ x: Double) -> MapTerrainBuilding {
            MapTerrainBuilding(
                x: x, y: 0.5, width: 0.1, depth: 0.06, angle: 0, height: 0.05, roof: 0, wallColor: 0xE2D5B8, roofColor: 0xA8503A
            )
        }
        let terrain = MapTerrain.flat(
            buildings: [house(0.25), house(0.9)], scenery: [MapTerrainScenery(kind: .conifer, x: 0.9, y: 0.8, radius: 0.02)]
        )
        // A light of 4 m at the west house; 10 units are a meter.
        let lantern = MapPinModel(id: UUID(), name: "P", location: CGPoint(x: 50, y: 50), isPlayer: true, lightRadius: 4)
        let light = TableStructureLight(
            lighting: MapLighting(entries: [], walls: [], pins: [lantern], canvas: canvas, pixelsPerMeter: 10),
            memory: nil, canvas: canvas, meter: 10
        )

        let seen = TableTerrain(terrain: terrain, canvas: canvas).seen(in: light)

        #expect(seen.terrain.buildings?.map(\.x) == [0.25])
        #expect(seen.terrain.scenery.isEmpty)
        #expect(seen.remembered?.buildings == [])
        #expect(seen.surfaceHeight(at: CGPoint(x: 50, y: 50)) > 0)
        #expect(seen.surfaceHeight(at: CGPoint(x: 180, y: 50)) == 0)
    }

    @Test("A building seen before stands dimmed")
    func rememberedBuildingIsDimmed() {
        var terrain = MapTerrain.flat(buildings: [])
        terrain.scenery = [MapTerrainScenery(kind: .conifer, x: 0.5, y: 0.5, radius: 0.02)]
        var seen = TableTerrain(terrain: MapTerrain.flat(buildings: []), canvas: canvas)
        seen.remembered = terrain

        let mesh = TableTerrainSceneryMesh.make(terrain: seen, size: SIMD2(2, 1), metersPerPoint: 0.01)

        #expect(!mesh.parts.isEmpty)
        #expect(mesh.parts.keys.filter { !$0.isRemembered }.isEmpty)
    }

    @Test("Buildings wear their textures, have windows and take every roof", arguments: MapTerrainBuilding.Roof.allCases, [false, true])
    func buildingShapes(roof: MapTerrainBuilding.Roof, isRound: Bool) throws {
        let building = MapTerrainBuilding(
            x: 0.5, y: 0.5, width: 0.1, depth: 0.08, angle: 0.3, height: 0.06, roof: 0.03, wallColor: 0xE2D5B8, roofColor: 0xA8503A,
            base: 0.01, roofStyle: roof, isRound: isRound, floors: 2, wallPattern: 1, roofPattern: 2
        )
        let terrain = MapTerrain.flat(buildings: [building], meter: 0.004)
        #expect(terrain.textureIds.count == 2)
        let mesh = TableTerrainSceneryMesh.make(
            terrain: TableTerrain(terrain: terrain, canvas: canvas), size: SIMD2<Float>(2, 1), metersPerPoint: 0.01
        )
        #expect(Set(mesh.textured.keys.map(\.textureId)) == terrain.textureIds)
        // The windows are plain colour before the textured walls.
        #expect(!mesh.parts.isEmpty)
        #expect(mesh.textured.values.allSatisfy { $0.coordinates.count == $0.positions.count })
        // Nothing reaches below the raised base or above the roof: 2 map units to the meter of the table's 0.01.
        let heights = mesh.positions.map(\.y)
        #expect((heights.min() ?? 0) >= 0.019)
        #expect((heights.max() ?? 1) <= 0.201)
    }

    @Test("Sails, turbines, wheels and boats stand on the table within their block", arguments: MapTerrainBuilding.Shape.allCases)
    func standingShapes(shape: MapTerrainBuilding.Shape) throws {
        let building = MapTerrainBuilding(
            x: 0.5, y: 0.5, width: 0.1, depth: 0.02, angle: 0.4, height: 0.1, roof: 0, wallColor: 0x5C3821, roofColor: 0xEDE6D2,
            base: 0.02, shape: shape
        )
        let terrain = MapTerrain.flat(buildings: [building])
        #expect(try #require(MapTerrain(storedData: terrain.storedData)) == terrain)
        let mesh = TableTerrainSceneryMesh.make(
            terrain: TableTerrain(terrain: terrain, canvas: canvas), size: SIMD2<Float>(2, 1), metersPerPoint: 0.01
        )
        #expect(!mesh.positions.isEmpty)
        // 0.02 and 0.1 of the longer side of 200 map units at 0.01 m: from 0.04 to 0.24, a hand's width more for the rims.
        let heights = mesh.positions.map(\.y)
        #expect((heights.min() ?? 0) >= 0.03)
        #expect((heights.max() ?? 1) <= 0.25)
        // Nothing reaches far beyond the block it was given.
        #expect(mesh.positions.allSatisfy { abs($0.x) < 0.14 && abs($0.z) < 0.14 })
    }

    @Test("A shape of a newer version is a plain block, and a block without one reads")
    func unknownShape() throws {
        let data = Data(#"{"buildings":[{"a":0,"c":1,"d":0.1,"h":0.1,"k":99,"r":0,"s":0,"t":2,"w":0.1,"x":0.5,"y":0.5}],"columns":2,"heights":"AAAAAA==","relief":0,"rows":2,"scenery":[],"sceneryWash":0}"#.utf8)
        let terrain = try #require(MapTerrain(storedData: data))
        #expect(terrain.buildings?.first?.shape == 99)
        let mesh = TableTerrainSceneryMesh.make(
            terrain: TableTerrain(terrain: terrain, canvas: canvas), size: SIMD2<Float>(2, 1), metersPerPoint: 0.01
        )
        #expect(!mesh.positions.isEmpty)
    }

    @Test("A ray meets the raised ground before the board")
    func rayMeetsTheGround() throws {
        // From the south, looking north and down at 45 degrees onto a block that is 1 high north of z = 0.
        let lift: (SIMD3<Float>) -> Float = { $0.z < 0 ? 1 : 0 }
        let hit = try #require(TableTerrain.intersection(
            origin: [0, 3, 2], direction: [0, -1, -1], floor: 0, highest: 1, lift: lift
        ))
        // On the flat plane it would be at z = -1; the block's top is reached at z = 0.
        #expect(abs(hit.z) < 0.05)
        #expect(abs(hit.y - 1) < 0.05)

        let flat = try #require(TableTerrain.intersection(
            origin: [0, 3, 2], direction: [0, -1, -1], floor: 0, highest: 0, lift: { _ in 0 }
        ))
        #expect(abs(flat.z + 1) < 0.001)
        #expect(TableTerrain.intersection(origin: [0, 3, 2], direction: [0, 1, 0], floor: 0, highest: 1, lift: lift) == nil)
    }
}
#endif
