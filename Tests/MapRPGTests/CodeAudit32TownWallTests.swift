// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import MapRPG

@Suite("Code audit 32: town wall")
struct CodeAudit32TownWallTests {
    @Test("No wall of a walled village reaches into a road that passes it", arguments: 1...12)
    func wallLeavesRoadsOpen(seed: Int) {
        var settings = MapSettlementSettings()
        settings.hasWall = true
        settings.seed = UInt64(seed)

        let place = MapSettlementBuilder.build(settings)

        #expect(!place.walls.isEmpty)
        for wall in place.walls {
            let along = CGVector(dx: cos(wall.angle), dy: sin(wall.angle))
            let start = CGPoint(x: wall.center.x - along.dx * wall.width / 2, y: wall.center.y - along.dy * wall.width / 2)
            for road in place.streets {
                // The wall, made longer by half the road at both ends, meets no middle of a road.
                let reach = road.width / 2
                let from = CGPoint(x: start.x - along.dx * reach, y: start.y - along.dy * reach)
                let to = CGPoint(x: start.x + along.dx * (wall.width + reach), y: start.y + along.dy * (wall.width + reach))
                for (a, b) in zip(road.points, road.points.dropFirst()) {
                    #expect(MapSettlementGeometry.crossing(from, to, a, b) == nil, "a wall stands in a road at \(wall.center)")
                }
            }
        }
    }
}
