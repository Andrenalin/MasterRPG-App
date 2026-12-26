// @copyright André Trettin

import CoreGraphics
import Foundation

/// The drawn villages, towns and castles of a map: found by the colour of their roofs, and raised as houses, towers and
/// town walls.
enum MapPictureSettlements {
    struct Result {
        var buildings: [MapTerrainBuilding] = []
        /// Where the drawings of the settlements are: no trees and no mountains there.
        var taken: MapPicturePlane
    }

    private static let wallColor = 0xCDBF9F
    private static let stoneColor = 0x9A968E
    private static let maximumVillages = 250
    private static let maximumHousesPerTown = 60

    /// The roofs of one drawn settlement.
    private struct Settlement {
        let roofPixels: [Int]
        let box: CGRect
    }

    static func find(on ground: MapPictureGround, pixels: MapPicturePixels) -> Result {
        var result = Result(taken: MapPicturePlane(width: ground.width, height: ground.height))
        let roofs = ground.roofs.combined(with: ground.lettering) { $0 * (1 - $1) }
        // Towns first, with roofs far apart counted together: their houses stand between streets and squares.
        let towns = settlements(of: roofs, reach: ground.pixels(11), ground: ground).filter { town in
            town.box.width > 90 * ground.unit && Double(town.roofPixels.count) > 500 * ground.unit * ground.unit
        }
        for town in towns {
            take(town.box.insetBy(dx: -town.box.width * 0.1, dy: -town.box.height * 0.2), in: &result.taken)
            addTown(town, to: &result, ground: ground, pixels: pixels)
        }
        // Then villages, with only the roofs that touch: neighbors stay apart.
        let villages = settlements(of: roofs, reach: ground.pixels(4), ground: ground).filter { village in
            max(village.box.width, village.box.height) < 130 * ground.unit
                && result.taken[Int(village.box.midX), Int(village.box.midY)] == 0
        }
        for village in villages.prefix(maximumVillages) {
            addVillage(village, to: &result, ground: ground, pixels: pixels)
        }
        return result
    }

    /// The drawings with roofs on them; roofs up to twice `reach` apart belong to one.
    private static func settlements(of roofs: MapPicturePlane, reach: Int, ground: MapPictureGround) -> [Settlement] {
        let longer = Double(max(ground.width, ground.height))
        let smallest = max(8, Int(20 * ground.unit * ground.unit))
        return roofs.grown(reach).areas().compactMap { area in
            let roofPixels = area.pixels.filter { roofs.values[$0] > 0 }
            guard roofPixels.count >= smallest,
                  Double(max(area.width, area.height)) < longer * 0.4,
                  Double(min(area.width, area.height)) > 8 * ground.unit,
                  // A scale bar or a road is long and thin, a settlement is not.
                  max(area.width, area.height) < 3 * min(area.width, area.height),
                  // Scattered brown specks spread a wide area with next to no roof in it.
                  roofPixels.count * 80 >= area.width * area.height,
                  isDrawing(area, ground: ground) else { return nil }
            return Settlement(roofPixels: roofPixels, box: CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height))
        }
    }

    private static func house(
        at point: CGPoint, width: Double, angle: Double, roofColor: Int, ground: MapPictureGround
    ) -> MapTerrainBuilding {
        let longer = Double(max(ground.width, ground.height))
        return MapTerrainBuilding(
            x: point.x / Double(ground.width), y: point.y / Double(ground.height),
            width: width / longer, depth: width * 0.65 / longer, angle: angle,
            height: width * 0.42 / longer, roof: width * 0.34 / longer,
            wallColor: wallColor, roofColor: roofColor, roofStyle: .gable
        )
    }

    private static func addTown(_ town: Settlement, to result: inout Result, ground: MapPictureGround, pixels: MapPicturePixels) {
        let color = meanColor(of: town.roofPixels, pixels: pixels)
        let size = max(5 * ground.unit, town.box.width / 11)
        let spots = spread(town.roofPixels, width: ground.width, spacing: size * 1.1).prefix(maximumHousesPerTown)
        for (order, point) in spots.enumerated() {
            result.buildings.append(house(at: point, width: size, angle: Double(order % 5 - 2) * 0.25, roofColor: color, ground: ground))
        }
        if stoneShare(around: town.box, ground: ground) > 0.14 {
            result.buildings += wall(around: town.box, ground: ground)
        }
    }

    /// One house on the drawing of a village, with a tower where one is drawn behind it.
    private static func addVillage(
        _ village: Settlement, to result: inout Result, ground: MapPictureGround, pixels: MapPicturePixels
    ) {
        let box = village.box
        let color = meanColor(of: village.roofPixels, pixels: pixels)
        take(box.insetBy(dx: -box.width * 0.1, dy: -box.height * 0.2), in: &result.taken)
        // The drawing is about as wide as the roofs; the area around them is grown.
        let drawn = box.width - Double(2 * ground.pixels(4))
        let size = min(max(6 * ground.unit, drawn * 0.6), 30 * ground.unit)
        let center = meanPoint(of: village.roofPixels, width: ground.width)
        result.buildings.append(house(at: center, width: size, angle: 0, roofColor: color, ground: ground))
        // A tower drawn behind the house: grey stone above the roofs.
        let above = CGRect(x: box.minX, y: box.minY - box.height * 0.8, width: box.width, height: box.height * 0.8)
        guard stoneShare(in: above, ground: ground) > 0.16 else { return }
        let longer = Double(max(ground.width, ground.height))
        let width = size * 0.45
        result.buildings.append(MapTerrainBuilding(
            x: center.x / Double(ground.width), y: (center.y - size * 0.6) / Double(ground.height),
            width: width / longer, depth: width / longer, angle: 0,
            height: width * 1.6 / longer, roof: width * 0.8 / longer,
            wallColor: stoneColor, roofColor: color, roofStyle: .spire, isRound: true
        ))
        take(above, in: &result.taken)
    }

    private static func take(_ rect: CGRect, in taken: inout MapPicturePlane) {
        let minX = max(0, Int(rect.minX))
        let maxX = min(taken.width, Int(rect.maxX.rounded(.up)))
        let minY = max(0, Int(rect.minY))
        let maxY = min(taken.height, Int(rect.maxY.rounded(.up)))
        guard maxX > minX, maxY > minY else { return }
        for y in minY..<maxY {
            for x in minX..<maxX { taken.values[y * taken.width + x] = 1 }
        }
    }

    /// A drawn house has dark outlines and shadows; a warm patch of ground has none.
    private static func isDrawing(_ area: MapPicturePlane.Area, ground: MapPictureGround) -> Bool {
        let dark = area.pixels.count { ground.light.values[$0] < 80 }
        return Double(dark) > 0.1 * Double(area.pixels.count)
    }

    private static func meanPoint(of indices: [Int], width: Int) -> CGPoint {
        var x = 0
        var y = 0
        for index in indices {
            x += index % width
            y += index / width
        }
        return CGPoint(x: Double(x) / Double(indices.count) + 0.5, y: Double(y) / Double(indices.count) + 0.5)
    }

    private static func meanColor(of indices: [Int], pixels: MapPicturePixels) -> Int {
        var sum = SIMD3<Int>.zero
        for index in indices {
            sum &+= SIMD3(Int(pixels.bytes[index * 4]), Int(pixels.bytes[index * 4 + 1]), Int(pixels.bytes[index * 4 + 2]))
        }
        let mean = sum / indices.count
        return mean.x << 16 | mean.y << 8 | mean.z
    }

    /// Points of `indices` that are at least `spacing` apart.
    private static func spread(_ indices: [Int], width: Int, spacing: Double) -> [CGPoint] {
        var result: [CGPoint] = []
        for index in indices {
            let point = CGPoint(x: Double(index % width) + 0.5, y: Double(index / width) + 0.5)
            if !result.contains(where: { hypot($0.x - point.x, $0.y - point.y) < spacing }) {
                result.append(point)
            }
        }
        return result
    }

    private static func stoneShare(in rect: CGRect, ground: MapPictureGround) -> Double {
        let minX = max(0, Int(rect.minX))
        let maxX = min(ground.width, Int(rect.maxX.rounded(.up)))
        let minY = max(0, Int(rect.minY))
        let maxY = min(ground.height, Int(rect.maxY.rounded(.up)))
        guard maxX > minX, maxY > minY else { return 0 }
        var count = 0
        for y in minY..<maxY {
            for x in minX..<maxX where ground.stone[x, y] > 0 { count += 1 }
        }
        return Double(count) / Double((maxX - minX) * (maxY - minY))
    }

    /// The share of stone on the ring where the wall of a town would be drawn.
    private static func stoneShare(around box: CGRect, ground: MapPictureGround) -> Double {
        var count = 0
        let samples = 90
        for sample in 0..<samples {
            let angle = Double(sample) * 2 * .pi / Double(samples)
            let isStone = [0.92, 1.0, 1.08].contains { factor in
                let x = Int(box.midX + cos(angle) * box.width / 2 * factor)
                let y = Int(box.midY + sin(angle) * box.height / 2 * factor)
                return x >= 0 && y >= 0 && x < ground.width && y < ground.height && ground.stone[x, y] > 0
            }
            if isStone { count += 1 }
        }
        return Double(count) / Double(samples)
    }

    /// A wall around a town in straight pieces, with a tower at every third corner.
    private static func wall(around box: CGRect, ground: MapPictureGround) -> [MapTerrainBuilding] {
        let longer = Double(max(ground.width, ground.height))
        let pieces = 18
        let corners = (0..<pieces).map { piece in
            let angle = Double(piece) * 2 * .pi / Double(pieces)
            return CGPoint(x: box.midX + cos(angle) * box.width / 2, y: box.midY + sin(angle) * box.height / 2)
        }
        let thickness = max(2 * ground.unit, box.width * 0.025)
        var result: [MapTerrainBuilding] = []
        for (index, start) in corners.enumerated() {
            let end = corners[(index + 1) % pieces]
            result.append(MapTerrainBuilding(
                x: (start.x + end.x) / 2 / Double(ground.width), y: (start.y + end.y) / 2 / Double(ground.height),
                width: hypot(end.x - start.x, end.y - start.y) / longer, depth: thickness / longer,
                angle: atan2(end.y - start.y, end.x - start.x), height: thickness * 1.8 / longer, roof: 0,
                wallColor: stoneColor, roofColor: stoneColor
            ))
            guard index.isMultiple(of: 3) else { continue }
            result.append(MapTerrainBuilding(
                x: start.x / Double(ground.width), y: start.y / Double(ground.height),
                width: thickness * 2.2 / longer, depth: thickness * 2.2 / longer, angle: 0,
                height: thickness * 3 / longer, roof: 0, wallColor: stoneColor, roofColor: stoneColor, isRound: true
            ))
        }
        return result
    }
}
