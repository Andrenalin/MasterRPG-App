// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import simd

/// What "Generate Room" makes of one room of a map, before it is written into the map: the furniture, the texts, the ceiling and
/// the textures. Pure and seeded like the generator's layout.
struct MapRoomGeneration: Equatable, Sendable {
    enum Verdict: Equatable, Sendable {
        /// The room got everything.
        case generated
        /// The room is too small to put anything in; it got the texts, the ceiling and the textures only.
        case tooSmall
        /// The room is too large for the furnisher; it got the texts, the ceiling and the textures only.
        case tooLarge
    }

    var verdict: Verdict
    var kind: MapGeneratorKind
    /// The new furniture, in map units, hidden like the furniture of a generated map.
    var furniture: [MapEntryModel]
    var furnitureKinds: [MapFurnitureKind]
    /// What the room looks like, from the generator's tables; the writing model may put its own words in its place.
    var text: String
    var inventory: String
    /// How high the ceiling is, in meters.
    var ceiling: Double
    var floorTexture: MapGeneratorFloorTexture
    var wallTexture: MapGeneratorFloorTexture?
    var doorTexture: MapGeneratorFloorTexture?
    /// How large the floor is, in square meters.
    var area: Double
}

/// Makes a room of a map in the way the map generator makes the rooms of a place: what it is for decides what stands in it, how
/// high it is, and what its floor, walls and doors are made of.
enum MapRoomGenerator {
    /// A room smaller than this, in square meters, holds no furniture.
    static let minimumArea = 4.0
    /// A room larger than this, in square meters, is not furnished.
    static let maximumArea = 1500.0
    /// How high the top of a door is at most, in meters; under a lower ceiling it stays a hand's width below it.
    static let doorHeight = 2.1

    /// The kinds a room can be generated as: the rooms of the generator, not its halls, stairs and ways in from outside.
    static func selectableKinds(in period: MapPeriod) -> [MapGeneratorKind] {
        let excluded: Set<MapGeneratorKind> = [
            .entryStairs, .entranceTunnel, .caveOpening, .caveMouth, .sealedChamber, .mineEntrance, .sewerEntrance, .junction
        ]
        return MapGeneratorKind.allCases.filter { kind in
            let traits = kind.profile.traits
            return kind.exists(in: period) && !excluded.contains(kind) && !traits.contains(.stairs) && !traits.contains(.circulation)
        }
        .sorted {
            String(localized: $0.profile(in: period).name)
                .localizedStandardCompare(String(localized: $1.profile(in: period).name)) == .orderedAscending
        }
    }

    /// The kind a room's name says it is ("3. Kitchen"), the longest name that is in it; `nil` when none is.
    static func kind(named name: String, in period: MapPeriod = .fantasy) -> MapGeneratorKind? {
        let candidates = selectableKinds(in: period).compactMap { kind -> (kind: MapGeneratorKind, length: Int)? in
            let title = String(localized: kind.profile(in: period).name)
            guard containsWords(title, in: name) || containsWords(kind.englishName, in: name) else { return nil }
            return (kind, max(title.count, kind.englishName.count))
        }
        return candidates.max { $0.length < $1.length }?.kind
    }

    /// Whether `words` stand in `text` as words of their own: "den" is in "Wolf Den", not in "Garden".
    private static func containsWords(_ words: String, in text: String) -> Bool {
        guard !words.isEmpty else { return false }
        var search = text.startIndex..<text.endIndex
        while let found = text.range(of: words, options: [.caseInsensitive, .diacriticInsensitive], range: search, locale: .current) {
            let before = found.lowerBound > text.startIndex ? text[text.index(before: found.lowerBound)] : nil
            let after = found.upperBound < text.endIndex ? text[found.upperBound] : nil
            if before?.isLetter != true, after?.isLetter != true { return true }
            search = text.index(after: found.lowerBound)..<text.endIndex
        }
        return false
    }

    /// The answers of the generator that a room of a map is made like: a building for a building map, otherwise a dungeon.
    static func settings(isBuilding: Bool, period: MapPeriod = .fantasy) -> MapGeneratorSettings {
        var settings = MapGeneratorSettings()
        settings.structure = isBuilding ? .building : .dungeon
        settings.purpose = switch period {
        case .fantasy: isBuilding ? .house : .crypt
        case .modern: isBuilding ? .apartment : .bunker
        case .future: isBuilding ? .colonyHabitat : .spaceStation
        }
        settings.condition = .worn
        return settings
    }

    /// The text of a room's entry, made like the generator's: what it looks like, what lies in it, how high it is.
    static func content(text: String, inventory: String, ceiling: Double) -> String {
        var parts: [String] = []
        if !text.isEmpty { parts.append(text) }
        if !inventory.isEmpty { parts.append(String(localized: "Inventory", bundle: .module) + ": " + inventory) }
        let height = Measurement(value: ceiling, unit: UnitLength.meters).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1)))
        )
        parts.append(String(localized: "Ceiling height: \(height).", bundle: .module))
        return parts.joined(separator: "\n\n")
    }

    /// The line a door or window takes along its wall, in map units: through the middle of its long side.
    static func line(of polygon: [CGPoint]) -> (CGPoint, CGPoint)? {
        guard polygon.count >= 3, let rectangle = MapWallGeometry.minimumRectangle(of: polygon), rectangle.length > 0 else { return nil }
        let half = rectangle.length / 2
        return (
            CGPoint(x: rectangle.center.x - rectangle.direction.x * half, y: rectangle.center.y - rectangle.direction.y * half),
            CGPoint(x: rectangle.center.x + rectangle.direction.x * half, y: rectangle.center.y + rectangle.direction.y * half)
        )
    }

    /// The area of a polygon, in the square of its unit.
    static func area(of polygon: [CGPoint]) -> Double {
        guard polygon.count >= 3 else { return 0 }
        var sum = 0.0
        for index in polygon.indices {
            let a = polygon[index]
            let b = polygon[(index + 1) % polygon.count]
            sum += Double(a.x * b.y - b.x * a.y)
        }
        return abs(sum) / 2
    }

    /// A room made of `kind`.
    /// - Parameters:
    ///   - outline: The floor of the room, in map units.
    ///   - doors: The polygons of the doors in its walls, in map units.
    ///   - windows: The polygons of the windows in its walls.
    ///   - pixelsPerMeter: How many map units are a meter.
    static func generate(
        outline: [CGPoint], doors: [[CGPoint]], windows: [[CGPoint]], kind: MapGeneratorKind,
        settings: MapGeneratorSettings, pixelsPerMeter: Double, seed: UInt64
    ) -> MapRoomGeneration {
        let scale = max(pixelsPerMeter, 0.0001)
        var random = MapGeneratorRandom(seed: seed)
        let area = Self.area(of: outline) / (scale * scale)
        let ceiling = (random.double(kind.ceilingRange) * 10).rounded() / 10

        var furniture: [MapEntryModel] = []
        var kinds: [MapFurnitureKind] = []
        var verdict = MapRoomGeneration.Verdict.generated
        if area < minimumArea {
            verdict = .tooSmall
        } else if area > maximumArea {
            verdict = .tooLarge
        } else {
            // The furnisher works in meters from the corner of the room's box.
            let low = CGPoint(x: outline.map(\.x).min() ?? 0, y: outline.map(\.y).min() ?? 0)
            func meters(_ point: CGPoint) -> SIMD2<Float> {
                SIMD2(Float((point.x - low.x) / scale), Float((point.y - low.y) / scale))
            }
            func segments(_ polygons: [[CGPoint]]) -> [(SIMD2<Float>, SIMD2<Float>)] {
                polygons.compactMap { polygon in line(of: polygon).map { (meters($0.0), meters($0.1)) } }
            }
            let placed = MapGeneratorFurnisher.furnish(
                kind: kind, outline: outline.map(meters), doors: segments(doors), windows: segments(windows),
                ceiling: ceiling, settings: settings, random: &random
            )
            kinds = placed.map(\.kind)
            furniture = placed.map { item in
                let center = CGPoint(x: low.x + CGFloat(item.center.x) * scale, y: low.y + CGFloat(item.center.y) * scale)
                return MapEntryModel(
                    id: item.id,
                    name: String(localized: item.kind.title),
                    content: "",
                    coordinates: MapFurnitureShape.footprint(
                        center: center, width: CGFloat(item.width) * scale, depth: CGFloat(item.depth) * scale, angle: CGFloat(item.angle)
                    ),
                    roomType: .furniture,
                    textureId: MapSystemTexture.id(of: item.texture),
                    standingHeight: Double(item.height) * scale,
                    furnitureKind: item.kind,
                    isShown: item.isLit,
                    displayState: DisplayStateMask.groupHidden.rawValue
                )
            }
        }

        var textRandom = MapGeneratorRandom(seed: seed ^ 0x5DEE_CE66_D1CE_4E5B)
        let text = MapGeneratorTexts.description(of: kind, settings: settings, random: &textRandom)
        let inventory = MapGeneratorTexts.inventory(of: kinds, settings: settings, random: &textRandom)
        return MapRoomGeneration(
            verdict: verdict,
            kind: kind,
            furniture: furniture,
            furnitureKinds: kinds,
            text: text,
            inventory: inventory,
            ceiling: ceiling,
            floorTexture: MapGeneratorFloorTexture.texture(of: kind, settings: settings),
            wallTexture: MapGeneratorFloorTexture.texture(ofSurface: .wall, settings: settings),
            doorTexture: MapGeneratorFloorTexture.texture(ofSurface: .door, settings: settings),
            area: area
        )
    }
}
