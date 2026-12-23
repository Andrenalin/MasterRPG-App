// @copyright André Trettin

import Foundation

/// Fills some of the solid ground between the rooms of a dungeon with chambers that no door leads to: the ground the picture
/// would show as fog or rock. They are numbered after the rooms one can walk to. A random of their own keeps the layout of the
/// other rooms as it is.
enum MapGeneratorSealedRooms {
    /// The most chambers on a floor.
    static let maximumPerFloor = 3

    static func add(to floor: inout MapGeneratorFloor, seed: UInt64) {
        guard let bounds = floor.bounds else { return }
        var random = MapGeneratorRandom(seed: seed ^ 0x5EA1_ED00_D00D_CAFE)
        let wanted = min(maximumPerFloor, 1 + floor.areas.count(where: { !$0.isPassage }) / 7)
        var placed = 0
        var attempts = 0
        while placed < wanted, attempts < 40 {
            attempts += 1
            let width = random.int(2...3)
            let height = random.int(2...3)
            guard bounds.maxX - bounds.minX + 1 >= width, bounds.maxY - bounds.minY + 1 >= height else { continue }
            let rect = MapGeneratorRect(
                x: random.int(bounds.minX...(bounds.maxX - width + 1)),
                y: random.int(bounds.minY...(bounds.maxY - height + 1)),
                width: width, height: height
            )
            guard fits(rect, in: floor) else { continue }
            let id = random.uuid()
            floor.addArea(id: id, kind: .sealedChamber, cells: rect.cells)
            placed += 1
        }
    }

    /// Whether the rectangle lies in free ground and touches a room with at least one side, so that it hides behind a wall.
    static func fits(_ rect: MapGeneratorRect, in floor: MapGeneratorFloor) -> Bool {
        let cells = rect.cells
        guard cells.allSatisfy({ floor.owner[$0] == nil }) else { return false }
        // Where it touches the rooms: along the sides it shares a wall, and only so.
        var touches = false
        for cell in cells {
            for side in MapGeneratorSide.allCases {
                let next = cell.moved(side)
                if rect.contains(next) { continue }
                if floor.owner[next] != nil { touches = true }
            }
        }
        return touches
    }
}
