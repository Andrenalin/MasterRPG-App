// @copyright André Trettin

import CoreGraphics
import Foundation

extension MapLandscapeBuilder {
    /// How many named sights a land of this size and scale gets.
    private var wantedLandmarks: Int {
        let usual = switch settings.size {
        case .small: 3
        case .medium: 5
        case .large: 7
        case .huge: 10
        }
        return switch settings.scale {
        case .world: usual * 3 / 2
        case .region: usual
        case .local: 1
        case .battlefield: 0
        }
    }

    /// Ruins, towers, temples and the like, away from the settlements and each other. They are places like the villages,
    /// so they go without "Settlements and Roads", and the closer map of a hex has only those that lie on it.
    mutating func placeLandmarks() {
        guard settings.hasRoads, settings.scale.hasSettlements, !inheritance.isDetail || inheritance.addsOwnSettlements else { return }
        let canvas = raster.canvas
        let hex = MapLandscapeSettings.hexWidth
        var others = (settlements + inheritance.settlements).map(\.center)
        var used: [MapLandmarkKind: Int] = [:]
        var placed: [MapLandscapeSettlement] = []
        for _ in 0..<1_000 where placed.count < wantedLandmarks {
            let point = CGPoint(x: canvas.width * random.double(0.05...0.95), y: canvas.height * random.double(0.06...0.94))
            let index = raster.index(at: point)
            guard shore[index] > 0.01, !taken[index], !lava[index], slope(index) < 0.9,
                  others.allSatisfy({ hypot($0.x - point.x, $0.y - point.y) > hex * 2.4 }),
                  !isTakenOver(point, margin: hex) else { continue }
            // The one the map has the fewest of, so that there are not five lairs and no tower.
            let fitting = landmarks(at: index)
            let fewest = fitting.map { used[$0, default: 0] }.min()
            guard let kind = random.pick(fitting.filter { used[$0, default: 0] == fewest }) else { continue }
            used[kind, default: 0] += 1
            others.append(point)
            placed.append(MapLandscapeSettlement(center: point, isTown: false, landmark: kind))
        }
        settlements += placed
        for place in placed { build(place) }
    }

    /// What fits the ground at a sample.
    private func landmarks(at index: Int) -> [MapLandmarkKind] {
        let isDesert = settings.kind == .desert || climate(at: index) == .desert
        let isHigh = heights[index] > 0.3
        switch ground[index] {
        case .sand:
            // A beach is no desert.
            return isDesert ? [.pyramid, .ruins, .stoneCircle, .watchtower] : [.ruins, .watchtower]
        case .jungle:
            return [.jungleTemple, .ruins, .lair]
        case .rock:
            return isDesert ? [.ruins, .lair, .watchtower, .pyramid] : [.lair, .watchtower, .castle]
        case .forest:
            return [.lair, .ruins, .temple]
        case .snow:
            return [.ruins, .watchtower, .lair]
        case .mud:
            return [.ruins, .lair]
        case .ash:
            return [.lair, .ruins, .temple]
        case .grass, .steppe:
            return isHigh ? [.castle, .watchtower, .temple, .stoneCircle] : [.ruins, .stoneCircle, .temple, .castle, .watchtower]
        }
    }
}
