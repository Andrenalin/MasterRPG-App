// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import MapRPG
import simd

/// The ground of a landscape map as one viewer sees it on the table: the map's relief, flat wherever a hex cell or room is
/// still hidden from that viewer, so that the shape of the land gives nothing away. Pure, so it is tested on iOS.
struct TableTerrain: Sendable, Equatable {
    /// A polygon of the canvas.
    struct Outline: Sendable, Equatable {
        let points: [CGPoint]
        let bounds: CGRect

        init(_ points: [CGPoint]) {
            self.points = points
            let xs = points.map(\.x)
            let ys = points.map(\.y)
            let minX = xs.min() ?? 0
            let minY = ys.min() ?? 0
            bounds = CGRect(x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY)
        }

        /// Non-zero winding, like the fog of the board texture.
        func contains(_ point: CGPoint) -> Bool {
            guard points.count >= 3, bounds.contains(point) else { return false }
            var winding = 0
            var start = points[points.count - 1]
            for end in points {
                let cross = (end.x - start.x) * (point.y - start.y) - (point.x - start.x) * (end.y - start.y)
                if start.y <= point.y {
                    if end.y > point.y, cross > 0 { winding += 1 }
                } else if end.y <= point.y, cross < 0 {
                    winding -= 1
                }
                start = end
            }
            return winding != 0
        }
    }

    /// A hex cell of the map, which the ground is built from.
    struct Cell: Sendable, Equatable {
        let outline: Outline
        let isHidden: Bool
    }

    let terrain: MapTerrain
    /// The canvas of the map's rooms and pins.
    let canvas: CGSize
    let cells: [Cell]
    /// Hidden rooms that are no hex cells, fills among them.
    let hiddenRooms: [Outline]
    /// In the flashlight mode of a room map: the buildings and scenery that were seen before and are not lit now, which
    /// stand dimmed. `nil` outside that mode.
    var remembered: MapTerrain? = nil

    init(terrain: MapTerrain, canvas: CGSize, cells: [Cell] = [], hiddenRooms: [Outline] = []) {
        self.terrain = terrain
        self.canvas = canvas
        self.cells = cells
        self.hiddenRooms = hiddenRooms
    }

    /// `nil` for a flat map. The game master sees all of the relief.
    /// - Parameter viewers: whose night vision and darkvision count; `nil` for every pin of the party.
    @MainActor
    init?(mapModel: MapModel?, canvas: CGSize, isGameMaster: Bool, viewers: Set<UUID>? = nil) {
        guard let mapModel, let terrain = mapModel.terrain, terrain.isValid, canvas.width > 0, canvas.height > 0 else { return nil }
        // In the flashlight mode of a room map the light alone decides what stands there, as for the walls and the picture:
        // the rooms' reveal state does not count.
        if let light = TableStructureVisibility(mapModel: mapModel, isGameMaster: isGameMaster, viewers: viewers).light {
            self = TableTerrain(terrain: terrain, canvas: canvas).seen(in: light)
            return
        }
        self.init(
            terrain: terrain,
            canvas: canvas,
            cells: mapModel.entries.filter(\.isHexGrid).map {
                Cell(outline: Outline($0.coordinates), isHidden: !isGameMaster && !$0.isShown)
            },
            hiddenRooms: isGameMaster ? [] : mapModel.entries
                .filter { !$0.isHexGrid && !$0.isStructure && !$0.isShown }
                .map { Outline($0.coordinates) }
        )
    }

    /// The terrain as the players see it in the flashlight mode: what is lit stands as it is, what was only seen before is
    /// kept apart to be dimmed, and the rest is left out.
    func seen(in light: TableStructureLight) -> TableTerrain {
        let step = light.meter
        var litBuildings: [MapTerrainBuilding] = []
        var dimBuildings: [MapTerrainBuilding] = []
        for building in terrain.buildings ?? [] {
            let middle = CGPoint(x: building.x * canvas.width, y: building.y * canvas.height)
            // The middle counts too: a light inside a house may reach none of its walls.
            let brightness = max(
                light.brightest(building.footprint(canvas: canvas), step: step), light.brightness(at: middle)
            )
            if brightness > TableStructureLight.rememberedBrightness + 0.001 {
                litBuildings.append(building)
            } else if brightness > 0.001 {
                dimBuildings.append(building)
            }
        }
        var litScenery: [MapTerrainScenery] = []
        var dimScenery: [MapTerrainScenery] = []
        for item in terrain.scenery {
            let brightness = light.brightness(at: CGPoint(x: item.x * canvas.width, y: item.y * canvas.height))
            if brightness > TableStructureLight.rememberedBrightness + 0.001 {
                litScenery.append(item)
            } else if brightness > 0.001 {
                dimScenery.append(item)
            }
        }
        var lit = terrain
        lit.buildings = litBuildings
        lit.scenery = litScenery
        var dim = terrain
        dim.buildings = dimBuildings
        dim.scenery = dimScenery
        var result = TableTerrain(terrain: lit, canvas: canvas)
        result.remembered = dim
        return result
    }

    func isHidden(_ point: CGPoint) -> Bool {
        cells.contains { $0.isHidden && $0.outline.contains(point) } || isInHiddenRoom(point)
    }

    func isInHiddenRoom(_ point: CGPoint) -> Bool {
        hiddenRooms.contains { $0.contains(point) }
    }

    /// The relief at a point, hidden or not, in the map's own unit.
    func relief(at point: CGPoint) -> Double {
        terrain.height(at: point, canvas: canvas)
    }

    /// How high the ground stands at a point for this viewer, in the map's own unit.
    func height(at point: CGPoint) -> Double {
        isHidden(point) ? 0 : relief(at: point)
    }

    /// How high a pin stands at a point for this viewer: on the ground, or on the roof of a building there.
    func surfaceHeight(at point: CGPoint) -> Double {
        guard !isHidden(point) else { return 0 }
        let roof = max(
            terrain.buildingTop(at: point, canvas: canvas), remembered?.buildingTop(at: point, canvas: canvas) ?? 0
        )
        return relief(at: point) + roof
    }

    /// The highest a pin can stand, in the map's own unit.
    var highest: Double {
        let longer = max(canvas.width, canvas.height)
        let roofs = ((terrain.buildings ?? []) + (remembered?.buildings ?? [])).reduce(0) { max($0, $1.top) }
        return (terrain.relief + roofs) * longer
    }

    /// Where a ray from above first meets the ground: it walks down from the highest ground to the flat plane, so that a
    /// drag over a mountain stays under the finger.
    /// - Parameters:
    ///   - floor: the height of the flat plane.
    ///   - highest: how far above the plane the ground can reach.
    ///   - lift: how far above the plane the ground stands under a point.
    /// - Returns: `nil` for a ray that never comes down to the plane.
    static func intersection(
        origin: SIMD3<Float>, direction: SIMD3<Float>, floor: Float, highest: Float, lift: (SIMD3<Float>) -> Float
    ) -> SIMD3<Float>? {
        guard abs(direction.y) > 0.000_001 else { return nil }
        let end = (floor - origin.y) / direction.y
        guard end.isFinite, end >= 0 else { return nil }
        let start = direction.y < 0 ? max((floor + highest - origin.y) / direction.y, 0) : end
        func isBelowGround(_ distance: Float) -> Bool {
            let point = origin + direction * distance
            return point.y <= floor + lift(point)
        }
        let steps = 64
        var above = start
        for step in 1...steps {
            let distance = start + (end - start) * Float(step) / Float(steps)
            guard isBelowGround(distance) else {
                above = distance
                continue
            }
            var below = distance
            for _ in 0..<8 {
                let middle = (above + below) / 2
                if isBelowGround(middle) { below = middle } else { above = middle }
            }
            return origin + direction * below
        }
        return origin + direction * end
    }
}

/// The ground of a landscape map as triangles in the image plane's own space (x and z, meters, y up), with the coordinates of
/// the board texture, so that the map picture lies on it.
struct TableTerrainMesh: Equatable, Sendable {
    /// The ground itself.
    var ground = TableStructureMesh.Part()
    /// The sides where revealed ground stands above what is around it: a hidden cell, or the edge of the map.
    var cliffs = TableStructureMesh.Part()

    /// The most triangles the ground is cut into.
    private static let triangleBudget = 150_000

    private struct Patch {
        let points: [CGPoint]
        let isHidden: Bool
    }

    private struct Edge: Hashable {
        let a: SIMD2<Int32>
        let b: SIMD2<Int32>

        init(_ first: CGPoint, _ second: CGPoint) {
            func key(_ point: CGPoint) -> SIMD2<Int32> {
                SIMD2<Int32>(Int32(clamping: Int((point.x * 2).rounded())), Int32(clamping: Int((point.y * 2).rounded())))
            }
            let x = key(first)
            let y = key(second)
            let isOrdered = (x.x, x.y) <= (y.x, y.y)
            a = isOrdered ? x : y
            b = isOrdered ? y : x
        }
    }

    /// The hex cells where they cover the whole map, so that revealed and hidden ground meet on the lines of the grid;
    /// otherwise squares.
    private static func patches(of terrain: TableTerrain) -> [Patch] {
        let canvas = terrain.canvas
        let covered = terrain.cells.reduce(0) { $0 + abs(area($1.outline.points)) }
        if covered >= canvas.width * canvas.height * 0.99 {
            return terrain.cells
                .filter { abs(area($0.outline.points)) > 1 }
                .map { Patch(points: $0.outline.points, isHidden: $0.isHidden) }
        }
        let longSide = 48
        let side = max(canvas.width, canvas.height) / Double(longSide)
        let columns = max(1, Int((canvas.width / side).rounded()))
        let rows = max(1, Int((canvas.height / side).rounded()))
        var result: [Patch] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let left = canvas.width * Double(column) / Double(columns)
                let right = canvas.width * Double(column + 1) / Double(columns)
                let top = canvas.height * Double(row) / Double(rows)
                let bottom = canvas.height * Double(row + 1) / Double(rows)
                let points = [CGPoint(x: left, y: top), CGPoint(x: right, y: top), CGPoint(x: right, y: bottom), CGPoint(x: left, y: bottom)]
                let middle = CGPoint(x: (left + right) / 2, y: (top + bottom) / 2)
                result.append(Patch(points: points, isHidden: terrain.cells.contains { $0.isHidden && $0.outline.contains(middle) }))
            }
        }
        return result
    }

    private static func area(_ points: [CGPoint]) -> Double {
        var sum = 0.0
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            sum += points[index].x * next.y - next.x * points[index].y
        }
        return sum / 2
    }

    /// - Parameters:
    ///   - board: how the plane's texture covers the plane.
    ///   - metersPerPoint: the table's size of one map unit.
    static func make(terrain: TableTerrain, board: TableStructureMesh.BoardCoordinates, metersPerPoint: Float) -> TableTerrainMesh {
        var mesh = TableTerrainMesh()
        let canvas = terrain.canvas
        let patches = patches(of: terrain)
        let sectors = patches.reduce(0) { $0 + $1.points.count }
        guard sectors > 0 else { return mesh }
        // How many times each side of a patch is divided.
        let divisions = min(6, max(2, Int((Double(triangleBudget) / Double(sectors)).squareRoot())))

        func position(_ point: CGPoint, height: Double) -> SIMD3<Float> {
            SIMD3<Float>(
                Float(point.x / canvas.width - 0.5) * board.width,
                Float(height) * metersPerPoint,
                Float(point.y / canvas.height - 0.5) * board.depth
            )
        }
        func ground(_ point: CGPoint) -> Double {
            terrain.isInHiddenRoom(point) ? 0 : terrain.relief(at: point)
        }

        var shownEdges: [Edge: Int] = [:]
        for patch in patches where !patch.isHidden {
            for index in patch.points.indices {
                shownEdges[Edge(patch.points[index], patch.points[(index + 1) % patch.points.count]), default: 0] += 1
            }
        }

        for patch in patches {
            let count = Double(patch.points.count)
            let middle = CGPoint(
                x: patch.points.reduce(0) { $0 + $1.x } / count,
                y: patch.points.reduce(0) { $0 + $1.y } / count
            )
            let steps = patch.isHidden ? 1 : divisions
            for index in patch.points.indices {
                let start = patch.points[index]
                let end = patch.points[(index + 1) % patch.points.count]
                // A side of no length has no sector: the outer cells are clamped to the canvas.
                guard hypot(end.x - start.x, end.y - start.y) > 0.5 else { continue }
                // The sector between the middle and one side, cut into `steps` rows of small triangles.
                var indices: [[UInt32]] = []
                for i in 0...steps {
                    var row: [UInt32] = []
                    for j in 0...(steps - i) {
                        let towardStart = Double(i) / Double(steps)
                        let towardEnd = Double(j) / Double(steps)
                        let point = CGPoint(
                            x: middle.x + (start.x - middle.x) * towardStart + (end.x - middle.x) * towardEnd,
                            y: middle.y + (start.y - middle.y) * towardStart + (end.y - middle.y) * towardEnd
                        )
                        let place = position(point, height: patch.isHidden ? 0 : ground(point))
                        row.append(mesh.ground.append(place, board: board))
                    }
                    indices.append(row)
                }
                for i in 0..<steps {
                    for j in 0..<(steps - i) {
                        mesh.ground.appendTriangle(indices[i][j], indices[i + 1][j], indices[i][j + 1])
                        if i + j + 1 < steps {
                            mesh.ground.appendTriangle(indices[i + 1][j], indices[i + 1][j + 1], indices[i][j + 1])
                        }
                    }
                }
                guard !patch.isHidden, shownEdges[Edge(start, end)] == 1 else { continue }
                for step in 0..<divisions {
                    func along(_ part: Int) -> CGPoint {
                        let share = Double(part) / Double(divisions)
                        return CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
                    }
                    let first = along(step)
                    let second = along(step + 1)
                    let firstHeight = ground(first)
                    let secondHeight = ground(second)
                    guard firstHeight > 0.5 || secondHeight > 0.5 else { continue }
                    let low1 = mesh.cliffs.append(position(first, height: 0), board: board)
                    let low2 = mesh.cliffs.append(position(second, height: 0), board: board)
                    let high1 = mesh.cliffs.append(position(first, height: firstHeight), board: board)
                    let high2 = mesh.cliffs.append(position(second, height: secondHeight), board: board)
                    mesh.cliffs.indices.append(contentsOf: [low1, low2, high2, low1, high2, high1])
                }
            }
        }
        return mesh
    }
}

private extension TableStructureMesh.Part {
    /// A vertex seen from above on the board texture.
    mutating func append(_ position: SIMD3<Float>, board: TableStructureMesh.BoardCoordinates) -> UInt32 {
        positions.append(position)
        normals.append(SIMD3<Float>(0, 1, 0))
        coordinates.append(board.coordinates(x: position.x, z: position.z))
        return UInt32(positions.count - 1)
    }

    /// A triangle of the ground, wound so that it faces up.
    mutating func appendTriangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
        let first = positions[Int(a)]
        let facing = simd_cross(positions[Int(b)] - first, positions[Int(c)] - first).y
        indices.append(contentsOf: facing >= 0 ? [a, b, c] : [a, c, b])
    }
}

#endif
