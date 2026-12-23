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
