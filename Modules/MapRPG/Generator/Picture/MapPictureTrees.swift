// @copyright André Trettin

import Foundation

/// The trees of a drawn map: one for every crown that stands alone, and rows of them where the crowns form a wood.
enum MapPictureTrees {
    private struct Spot {
        let index: Int
        let depth: Float
        let order: UInt64
    }

    static func trees(on ground: MapPictureGround, excluding taken: MapPicturePlane, pixels: MapPicturePixels) -> [MapTerrainScenery] {
        let green = ground.trees.combined(with: taken) { $0 * (1 - $1) }
            .shrunk(1).grown(1)
        let depth = green.depth()
        let crown = crownRadius(of: green, ground: ground)
        let longer = Double(max(ground.width, ground.height))

        // The middle of a crown lies deeper in the green than its rim, so the deepest spots get their tree first.
        let spots = green.values.indices.compactMap { index -> Spot? in
            let inside = depth.values[index]
            guard Double(inside) >= max(1.5, crown * 0.35) else { return nil }
            // A fixed scramble of the position, so that equally deep spots do not fill a wood row by row.
            let order = UInt64(index).multipliedReportingOverflow(by: 0x9E37_79B9_7F4A_7C15).partialValue
            return Spot(index: index, depth: min(inside, Float(crown)), order: order)
        }.sorted { ($0.depth, $0.order) > ($1.depth, $1.order) }

        var spread = 1.0
        var chosen: [(index: Int, radius: Double)] = []
        repeat {
            chosen = place(spots, width: ground.width, radius: crown * spread)
            spread *= max(1.08, (Double(chosen.count) / Double(MapTerrain.maximumScenery)).squareRoot())
        } while chosen.count > MapTerrain.maximumScenery

        return chosen.map { tree in
            let x = tree.index % ground.width
            let y = tree.index / ground.width
            return MapTerrainScenery(
                kind: kind(at: tree.index, green: green, ground: ground, pixels: pixels, reach: Int(crown)),
                x: (Double(x) + 0.5) / Double(ground.width),
                y: (Double(y) + 0.5) / Double(ground.height),
                radius: (tree.radius / longer * 100_000).rounded() / 100_000
            )
        }
    }

    /// The radius of a drawn crown, from the roundish green areas that stand by themselves. Mostly the middle one of them.
    /// Where trees are drawn large, the specks of the woods' texture outnumber them: then the large areas count, as long
    /// as many of them share one size, unlike the irregular patches of a small wood.
    private static func crownRadius(of green: MapPicturePlane, ground: MapPictureGround) -> Double {
        let smallest = ground.pixels(4) * ground.pixels(4)
        let sizes = green.areas().compactMap { area -> Int? in
            let aspect = Double(area.width) / Double(area.height)
            guard area.pixels.count >= smallest, aspect > 0.55, aspect < 1.6,
                  Double(area.pixels.count) > 0.5 * Double(area.width * area.height),
                  area.width < ground.pixels(80) else { return nil }
            return area.pixels.count
        }.sorted()
        var typical = 7 * ground.unit
        if sizes.count >= 5 {
            var middle = sizes[sizes.count / 2]
            // The size that half of the green lies above.
            let half = sizes.reduce(0, +) / 2
            var sum = 0
            let heavy = sizes.first { size in
                sum += size
                return sum >= half
            } ?? middle
            let large = sizes.filter { Double($0) >= 0.36 * Double(heavy) }
            if large.count >= 10, Double(large[large.count * 3 / 4]) < 1.8 * Double(large[large.count / 4]) {
                middle = large[large.count / 2]
            }
            typical = (Double(middle) / .pi).squareRoot()
        }
        return min(max(typical, max(3, 4 * ground.unit)), 28 * ground.unit)
    }

    /// Takes the spots in their order, leaving out those too close to one taken before.
    private static func place(_ spots: [Spot], width: Int, radius: Double) -> [(index: Int, radius: Double)] {
        let spacing = max(2, radius * 1.35)
        var cells: [SIMD2<Int32>: [SIMD2<Float>]] = [:]
        var result: [(index: Int, radius: Double)] = []
        for spot in spots {
            let point = SIMD2<Float>(Float(spot.index % width), Float(spot.index / width))
            let cell = SIMD2<Int32>(Int32(Double(point.x) / spacing), Int32(Double(point.y) / spacing))
            var isFree = true
            search: for dy: Int32 in -1...1 {
                for dx: Int32 in -1...1 {
                    for other in cells[cell &+ SIMD2(dx, dy)] ?? [] {
                        let offset = other - point
                        if Double((offset * offset).sum()) < spacing * spacing {
                            isFree = false
                            break search
                        }
                    }
                }
            }
            guard isFree else { continue }
            cells[cell, default: []].append(point)
            result.append((spot.index, max(Double(spot.depth), radius * 0.7)))
        }
        return result
    }

    /// Conifers are drawn in a bluer green than leaf trees; on white ground they carry snow.
    private static func kind(
        at index: Int, green: MapPicturePlane, ground: MapPictureGround, pixels: MapPicturePixels, reach: Int
    ) -> MapTerrainScenery.Kind {
        let centerX = index % ground.width
        let centerY = index / ground.width
        var sum = SIMD3<Int>.zero
        var count = 0
        var white = 0
        var around = 0
        let reach = max(2, reach)
        for y in max(0, centerY - 2 * reach)...min(ground.height - 1, centerY + 2 * reach) {
            for x in max(0, centerX - 2 * reach)...min(ground.width - 1, centerX + 2 * reach) {
                let other = y * ground.width + x
                around += 1
                if ground.light.values[other] > 205 { white += 1 }
                guard abs(x - centerX) <= reach, abs(y - centerY) <= reach, green.values[other] > 0 else { continue }
                sum &+= SIMD3(Int(pixels.bytes[other * 4]), Int(pixels.bytes[other * 4 + 1]), Int(pixels.bytes[other * 4 + 2]))
                count += 1
            }
        }
        if white * 3 > around { return .snowConifer }
        guard count > 0, sum.y > 0 else { return .broadleaf }
        return Double(sum.z) / Double(sum.y) > 0.6 ? .conifer : .broadleaf
    }
}
