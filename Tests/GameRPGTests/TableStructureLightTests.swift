// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import Foundation
import MapRPG
import simd
import Testing

@testable import GameRPG

@Suite("Walls in the flashlight mode on the table", .tags(.table3D))
@MainActor
struct TableStructureLightTests {
    private let canvas = CGSize(width: 200, height: 100)

    private func light(pinAt x: Double) -> TableStructureLight {
        let pin = MapPinModel(id: UUID(), name: "", location: CGPoint(x: x, y: 50), isPlayer: true)
        return TableStructureLight(
            lighting: MapLighting(entries: [], walls: [], pins: [pin], canvas: canvas, pixelsPerMeter: 10),
            memory: nil, canvas: canvas, meter: 10
        )
    }

    @Test("A structure is seen when light falls on any part of its outline")
    func seen() {
        // A long wall whose corners are far outside the torch: its middle is inside.
        let long = [CGPoint(x: 0, y: 60), CGPoint(x: 200, y: 60), CGPoint(x: 200, y: 64), CGPoint(x: 0, y: 64)]
        #expect(light(pinAt: 100).isSeen(long, step: 5))
        #expect(!light(pinAt: 100).isSeen([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)], step: 5))
    }

    @Test("A face is cut into strips, each as bright as the light on it, and stays the same face")
    func strips() throws {
        let board = TableStructureMesh.BoardCoordinates(width: 4, depth: 2, topV: 0)
        let ring: [SIMD2<Float>] = [[-1, 0], [1, 0], [1, 0.1], [-1, 0.1]]
        let mesh = try #require(TableStructureMesh.make(ring: ring, height: 0.3, board: board, faceTextureAspect: 1))
        // Bright on the left half, dark on the right.
        let shaded = mesh.faces.shaded(stripWidth: 0.1, unshaded: 4) { middle, _ in middle.x < 0 ? 4 : 0 }

        #expect(Set(shaded.keys) == [0, 4])
        let bright = try #require(shaded[4])
        let dark = try #require(shaded[0])
        #expect(bright.positions.allSatisfy { $0.x <= 0.000_1 })
        #expect(dark.positions.allSatisfy { $0.x >= -0.000_1 })
        for part in [bright, dark] {
            #expect(part.positions.count == part.coordinates.count && part.positions.count == part.normals.count)
            #expect(part.indices.allSatisfy { Int($0) < part.positions.count })
        }
        // Nothing of the faces is lost.
        #expect(abs(area(bright) + area(dark) - area(mesh.faces)) < 0.000_1)
    }

    @Test("A torch turns a face orange-yellow, a lantern leaves it white")
    func warmth() {
        let near = CGPoint(x: 100, y: 55)
        var lantern = MapPinModel(id: UUID(), name: "", location: CGPoint(x: 100, y: 50), isPlayer: true)
        lantern.lightRadius = MapPinLight.lantern.meters
        let white = MapLighting(entries: [], walls: [], pins: [lantern], canvas: canvas, pixelsPerMeter: 10)

        #expect(light(pinAt: 100).warmth(at: near) == 1)
        #expect(white.warmth(of: near) == 0)
        let warm = TableStructureShade(brightness: 1, warmth: 1).tint
        #expect(warm.x > warm.y && warm.y > warm.z)
        #expect(TableStructureShade(brightness: 1, warmth: 0).tint == SIMD3(repeating: 1))
    }

    private func area(_ part: TableStructureMesh.Part) -> Float {
        stride(from: 0, to: part.indices.count, by: 3).reduce(0) { total, index in
            let corners = (0..<3).map { part.positions[Int(part.indices[index + $0])] }
            return total + simd_length(simd_cross(corners[1] - corners[0], corners[2] - corners[0])) / 2
        }
    }
}
#endif
