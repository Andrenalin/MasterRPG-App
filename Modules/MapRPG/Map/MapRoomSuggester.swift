// @copyright André Trettin

import CoreGraphics
import Foundation

/// Finds the rooms that the walls, doors and windows of a map enclose. It works on the shapes the user drew, not on the
/// picture, in the map's canvas coordinates.
///
/// How it works:
/// 1. The walls, doors and windows are drawn into a bitmap, and so are the rooms the map has. The bitmap is as fine as the
///    thinnest wall needs (a wall is at least a few pixels thick) and no bigger than a few thousand pixels. A door or window
///    counts as a wall: it closes the gap it stands in. The walls grow a little (`gapClosing`) so that the small gaps where
///    drawn or found walls do not meet exactly are closed.
/// 2. What is left, the free space, falls apart into areas. The areas that reach the edge of the picture are the outside.
///    Areas that are too small to hold a room (the slits where drawn walls do not meet exactly) are dropped, and so are
///    areas that existing rooms already cover.
/// 3. Every pixel of a wall belongs to the nearest area: a wall between two rooms is split along its middle, and a wall
///    between a room and the outside too. A room is its area and the half of every wall around it.
/// 4. A room grows by one pixel more, so it goes over the middle of the wall and two rooms next to each other overlap.
/// 5. The outline of each room is traced and reduced to the corners that matter.
enum MapRoomSuggester {
    /// The least thickness, in bitmap pixels, the thinnest wall is drawn with.
    static let thinnestWall = 6.0
    /// The most pixels the longer side of the bitmap has.
    static let maximumLongSide = 2400.0
    /// How far each wall grows, as a share of its thickness, to close the gaps where two walls do not quite meet. Measured on
    /// the walls the wall search found on a real map: a growth of 3 pixels on a wall 11 pixels thick (0.27) left a gap open, 4
    /// pixels (0.36) closed them all, and up to 8 pixels (0.73) found the same rooms.
    static let gapClosing = 0.4
    /// How much of an area an existing room must cover for the area not to be suggested again.
    static let maximumCoveredShare = 0.5
    /// How far the room goes over the middle of the wall, in map units.
    static let overshoot = 1.0

    /// - Parameters:
    ///   - structures: The outlines of the walls, doors and windows.
    ///   - rooms: The outlines of the rooms the map has.
    ///   - canvasSize: The size of the map's canvas.
    /// - Returns: The outline of each room, in reading order of its middle. Empty when nothing is enclosed.
    static func rooms(structures: [[CGPoint]], rooms: [[CGPoint]], canvasSize: CGSize) -> [[CGPoint]] {
        areas(structures: structures, doors: [], rooms: rooms, canvasSize: canvasSize).rooms
    }

    /// What the walls enclose: rooms, and, when the map has doors, the areas no door leads to, which are no rooms.
    struct Areas: Equatable, Sendable {
        /// The rooms, in reading order of their middle.
        var rooms: [[CGPoint]] = []
        /// The enclosed areas that no door touches: solid ground between the rooms, which players are not meant to see.
        var closed: [[CGPoint]] = []
    }

    /// - Parameters:
    ///   - structures: The outlines of the walls, doors and windows (the doors too).
    ///   - doors: The outlines of the doors. Once the map has one that a room touches, an area without a door is `closed`.
    ///   - rooms: The outlines of the rooms the map has.
    ///   - canvasSize: The size of the map's canvas.
    static func areas(structures: [[CGPoint]], doors: [[CGPoint]], rooms: [[CGPoint]], canvasSize: CGSize) -> Areas {
        let walls = structures.filter { $0.count >= 3 && $0.allSatisfy { $0.x.isFinite && $0.y.isFinite } }
        let longSide = Double(max(canvasSize.width, canvasSize.height))
        guard !walls.isEmpty, canvasSize.width > 0, canvasSize.height > 0, longSide.isFinite else { return Areas() }

        // How thick a wall is: the thin quarter of them, so a few thick blocks do not coarsen the bitmap.
        let thicknesses = walls.map(MapWallRaster.thickness(of:)).filter { $0 > 0 }.sorted()
        guard !thicknesses.isEmpty else { return Areas() }
        let thin = thicknesses[thicknesses.count / 4]
        var scale = max(1, thinnestWall / thin)
        scale = min(scale, maximumLongSide / longSide)
        let width = max(8, Int((Double(canvasSize.width) * scale).rounded(.up)))
        let height = max(8, Int((Double(canvasSize.height) * scale).rounded(.up)))
        func pixels(_ polygon: [CGPoint]) -> [CGPoint] { polygon.map { CGPoint(x: $0.x * scale, y: $0.y * scale) } }

        let thicknessPixels = max(thinnestWall, thin * scale)
        var wall = [Bool](repeating: false, count: width * height)
        for polygon in walls { MapWallRaster.fill(pixels(polygon), into: &wall, width: width, height: height) }
        guard wall.contains(true) else { return Areas() }
        // Slits of a pixel where two drawn walls do not quite meet are no way out.
        wall = MapWallMorphology.dilate(wall, width: width, height: height)
        // Walls the wall search found leave wider gaps at their corners and joints: a few pixels, a fraction of the wall's
        // thickness. To tell which areas are enclosed, the walls grow on every side until such a gap is closed. The rooms
        // themselves are cut along the middle of the walls as they are, not of the grown ones, so their corners stay square.
        var closed = wall
        for _ in 1..<max(1, Int((gapClosing * thicknessPixels).rounded(.up))) {
            closed = MapWallMorphology.dilate(closed, width: width, height: height)
        }

        var existing = [Bool](repeating: false, count: width * height)
        for polygon in rooms where polygon.count >= 3 {
            MapWallRaster.fill(pixels(polygon), into: &existing, width: width, height: height)
        }

        let free = closed.map { !$0 }
        let (closedLabels, sizes) = MapWallGeometry.areas(of: free, width: width, height: height)
        guard !sizes.isEmpty else { return Areas() }
        var isRoom = [Bool](repeating: true, count: sizes.count)
        var covered = [Int](repeating: 0, count: sizes.count)
        // The doors, grown to where the free space beside them begins.
        var nearDoor = [Bool](repeating: false, count: width * height)
        for polygon in doors where polygon.count >= 3 { MapWallRaster.fill(pixels(polygon), into: &nearDoor, width: width, height: height) }
        if nearDoor.contains(true) {
            for _ in 0..<(max(1, Int((gapClosing * thicknessPixels).rounded(.up))) + 2) {
                nearDoor = MapWallMorphology.dilate(nearDoor, width: width, height: height)
            }
        }
        var touchesDoor = [Bool](repeating: false, count: sizes.count)
        for index in closedLabels.indices where closedLabels[index] > 0 {
            let area = Int(closedLabels[index]) - 1
            if existing[index] { covered[area] += 1 }
            if nearDoor[index] { touchesDoor[area] = true }
            let x = index % width, y = index / width
            if x == 0 || y == 0 || x == width - 1 || y == height - 1 { isRoom[area] = false }
        }
        let minimumSize = Int(9 * thicknessPixels * thicknessPixels)
        for area in sizes.indices {
            if sizes[area] < minimumSize || Double(covered[area]) >= Double(sizes[area]) * maximumCoveredShare {
                isRoom[area] = false
            }
        }
        guard isRoom.contains(true) else { return Areas() }

        // The areas grow back to where the walls are, through the closed gaps, and then claim the walls up to their middles.
        var labels = closedLabels
        if closed != wall {
            let regrown = claimWalls(wall: closed, labels: closedLabels, width: width, height: height)
            for index in labels.indices where labels[index] == 0 && !wall[index] { labels[index] = regrown[index] }
        }
        let owner = claimWalls(wall: wall, labels: labels, width: width, height: height)
        let grow = max(1, Int((overshoot * scale).rounded()))
        let epsilon = max(1.5, thicknessPixels * 0.3)
        // Once a door leads into some room, an area none leads into is solid ground, not a room.
        let hasDoors = isRoom.indices.contains { isRoom[$0] && touchesDoor[$0] }
        var result = Areas()
        // The box of every area, found in one pass over the bitmap instead of one for each room.
        var boxes = [PixelBox](repeating: PixelBox(), count: sizes.count)
        for index in owner.indices where owner[index] > 0 {
            boxes[Int(owner[index]) - 1].add(x: index % width, y: index / width)
        }
        for area in sizes.indices where isRoom[area] {
            // A scan that was stopped.
            guard !Task.isCancelled else { return Areas() }
            guard let room = outline(
                of: Int32(area + 1), in: boxes[area], owner: owner, wall: wall, width: width, height: height, grow: grow, epsilon: epsilon
            ) else { continue }
            let points = room.map { CGPoint(x: $0.x / scale, y: $0.y / scale) }
            if hasDoors && !touchesDoor[area] { result.closed.append(points) } else { result.rooms.append(points) }
        }
        func readingOrder(_ first: [CGPoint], _ second: [CGPoint]) -> Bool {
            let a = MapWallRaster.centroid(of: first), b = MapWallRaster.centroid(of: second)
            return a.y != b.y ? a.y < b.y : a.x < b.x
        }
        result.rooms.sort(by: readingOrder)
        result.closed.sort(by: readingOrder)
        return result
    }

    /// The smallest box of bitmap pixels around an area.
    private struct PixelBox {
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1

        mutating func add(x: Int, y: Int) {
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
        }
    }

    /// The area every pixel belongs to: a pixel of the free space to its own, a pixel of a wall to the nearest area (the 3-4
    /// chamfer distance, so a wall at an angle is split along its middle too).
    private static func claimWalls(wall: [Bool], labels: [Int32], width: Int, height: Int) -> [Int32] {
        var owner = labels
        var distance = [Int32](repeating: .max, count: wall.count)
        // Buckets by distance: the walls are thin, so there are few of them.
        var buckets: [[Int]] = [[]]
        func push(_ index: Int, _ cost: Int32, _ label: Int32) {
            guard cost < distance[index] else { return }
            distance[index] = cost
            owner[index] = label
            while buckets.count <= Int(cost) { buckets.append([]) }
            buckets[Int(cost)].append(index)
        }
        func neighbors(of index: Int, _ visit: (Int, Int32) -> Void) {
            let x = index % width, y = index / width
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
                    visit(ny * width + nx, dx == 0 || dy == 0 ? 3 : 4)
                }
            }
        }
        for index in wall.indices where !wall[index] && labels[index] > 0 {
            neighbors(of: index) { neighbor, step in
                if wall[neighbor] { push(neighbor, step, labels[index]) }
            }
        }
        var cost = 0
        while cost < buckets.count {
            var position = 0
            // The bucket may grow while it is walked: a step of 0 never happens, but a later bucket does.
            while position < buckets[cost].count {
                let index = buckets[cost][position]
                position += 1
                guard distance[index] == Int32(cost) else { continue }
                let label = owner[index]
                neighbors(of: index) { neighbor, step in
                    if wall[neighbor] { push(neighbor, Int32(cost) + step, label) }
                }
            }
            buckets[cost] = []
            cost += 1
        }
        return owner
    }

    /// The outline of one room in bitmap pixels: its pixels (area and half walls) grown by `grow` pixels into the walls.
    private static func outline(
        of label: Int32,
        in box: PixelBox,
        owner: [Int32],
        wall: [Bool],
        width: Int,
        height: Int,
        grow: Int,
        epsilon: Double
    ) -> [CGPoint]? {
        guard box.maxX >= box.minX else { return nil }
        // The room's box, with room to grow.
        let left = max(0, box.minX - grow), top = max(0, box.minY - grow)
        let right = min(width - 1, box.maxX + grow), bottom = min(height - 1, box.maxY + grow)
        let boxWidth = right - left + 1, boxHeight = bottom - top + 1
        var mask = [Bool](repeating: false, count: boxWidth * boxHeight)
        var isWall = mask
        for y in 0..<boxHeight {
            for x in 0..<boxWidth {
                let source = (y + top) * width + x + left
                mask[y * boxWidth + x] = owner[source] == label
                isWall[y * boxWidth + x] = wall[source]
            }
        }
        // Only the wall can be gone over: the free space of the next room is not.
        for _ in 0..<grow {
            let grown = MapWallMorphology.dilate(mask, width: boxWidth, height: boxHeight)
            for index in mask.indices where grown[index] && isWall[index] { mask[index] = true }
        }
        let corners = MapWallGeometry.outline(of: mask, width: boxWidth, height: boxHeight)
        guard corners.count >= 3 else { return nil }
        let simple = MapWallGeometry.simplifiedPolygon(corners, epsilon: epsilon)
        guard simple.count >= 3 else { return nil }
        return simple.map { CGPoint(x: $0.x + Double(left), y: $0.y + Double(top)) }
    }
}
