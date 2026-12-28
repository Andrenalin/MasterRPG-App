// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// How far the light of a pin reaches, in meters.
public enum MapPinLight: CaseIterable, Identifiable, Sendable {
    case none, candle, torch, lantern, beacon

    public var id: Double { meters }

    /// Whether it burns with an open flame, whose light is warm.
    var isFlame: Bool { self == .candle || self == .torch }

    public var meters: Double {
        switch self {
        case .none: 0
        case .candle: 2
        case .torch: 5
        case .lantern: 10
        case .beacon: 20
        }
    }

    public var title: LocalizedStringResource {
        switch self {
        case .none: LocalizedStringResource("No Light", bundle: .module)
        case .candle: LocalizedStringResource("Candle (2 m)", bundle: .module)
        case .torch: LocalizedStringResource("Torch (5 m)", bundle: .module)
        case .lantern: LocalizedStringResource("Lantern (10 m)", bundle: .module)
        case .beacon: LocalizedStringResource("Beacon (20 m)", bundle: .module)
        }
    }
}

public extension MapPinModel {
    /// The radius of the pin's light in meters: what was picked for it, else a torch for a player and none for everyone else.
    var lightMeters: Double {
        lightRadius ?? (isPlayer ? MapPinLight.torch.meters : MapPinLight.none.meters)
    }
}

/// What the lights of a map reach: walls, closed doors and imported sight lines stop them, open doors and windows let them
/// through. On a hex map a player's pin opens its own cell and the ring around it instead. Pure, so it is tested without a
/// view; the 2D map, the 3D table and the rule of which pins players see all ask it.
public struct MapLighting: Sendable {
    public struct Source: Equatable, Sendable {
        var position: CGPoint
        /// In map units.
        var radius: CGFloat
        /// Whether its ground is remembered: what players' lights pass over is, and what they see of a light of the map.
        var isRemembered: Bool
        /// A light of the map, such as a fireplace: it lights for the players only what one of their pins has a clear line to.
        /// A pin's own light needs none.
        var needsSight = false
        /// The light of a candle or torch, warm in colour.
        var isFlame = false
    }

    private struct Segment: Sendable {
        let start: CGPoint
        let end: CGPoint
        /// The wall polygon it is a side of; `nil` for a line without thickness.
        let body: Int?
    }

    public private(set) var sources: [Source]
    /// A pin of the party that sees in the dark now: with darkvision always, with night vision while a light is in sight.
    struct Seer: Equatable, Sendable {
        let pinId: UUID
        let position: CGPoint
        /// In map units.
        let range: CGFloat
    }

    private(set) var seers: [Seer] = []
    public let isHexMap: Bool
    /// Where the players look from: their pins, with or without a light of their own.
    private let eyes: [CGPoint]
    private let canvas: CGSize
    /// The hex cells open now.
    let openCells: [MapEntryModel]
    private let segments: [Segment]
    private let bodies: [[CGPoint]]
    /// A map unit per meter.
    private let meter: CGFloat

    /// How far light reaches into a wall, so that the wall itself is seen.
    private static let wallDepthMeters: CGFloat = 0.35

    /// A meter in map units: the map's own scale, else the one its walls are drawn at.
    public static func meter(pixelsPerMeter: Double, canvas: CGSize) -> CGFloat {
        pixelsPerMeter > 0 ? CGFloat(pixelsPerMeter) : MapStructureShape.defaultThickness(forCanvas: canvas) / 0.15
    }

    public init(entries: [MapEntryModel], walls: [MapWallModel], pins: [MapPinModel], canvas: CGSize, pixelsPerMeter: Double) {
        let meter = Self.meter(pixelsPerMeter: pixelsPerMeter, canvas: canvas)
        self.meter = meter
        let cells = entries.filter(\.isHexGrid)
        isHexMap = !cells.isEmpty
        self.canvas = canvas
        func position(of pin: MapPinModel) -> CGPoint {
            pin.location == .zero ? MapPinPlacement.defaultRoom(in: entries)?.center ?? .zero : pin.location
        }
        eyes = pins.filter { $0.isPlayer && $0.isShown }.map(position)
        sources = pins.compactMap { pin in
            guard pin.isShown else { return nil }
            let radius = CGFloat(pin.lightMeters) * meter
            // On a hex map the players' pins open cells, whatever they carry.
            guard radius > 0 || (!cells.isEmpty && pin.isPlayer) else { return nil }
            let isFlame = MapPinLight.allCases.contains { $0.isFlame && $0.meters == pin.lightMeters }
            return Source(position: position(of: pin), radius: radius, isRemembered: pin.isPlayer, isFlame: isFlame)
        }
        guard cells.isEmpty else {
            openCells = Self.ring(around: sources.filter(\.isRemembered).map(\.position), cells: cells)
            segments = []
            bodies = []
            return
        }
        openCells = []
        sources += entries.compactMap { entry in
            guard entry.isBurning, let shine = entry.furnitureKind?.lightMeters, let bounds = entry.coordinates.bounds else { return nil }
            return Source(
                position: CGPoint(x: bounds.midX, y: bounds.midY), radius: CGFloat(shine) * meter, isRemembered: true, needsSight: true,
                isFlame: entry.furnitureKind?.isFlameLight == true
            )
        }

        let openings = entries
            .filter { $0.roomType == .window || ($0.roomType == .door && $0.isShown) }
            .map { Self.grown($0.coordinates, by: meter * 0.3) }
            .filter { $0.count >= 3 }
        var segments: [Segment] = []
        var bodies: [[CGPoint]] = []
        func add(_ start: CGPoint, _ end: CGPoint, body: Int?) {
            for piece in Self.cut(start, end, by: openings) {
                segments.append(Segment(start: piece.0, end: piece.1, body: body))
            }
        }
        func addOutline(_ outline: [CGPoint], isBody: Bool) {
            guard outline.count >= 3 else { return }
            let body = isBody ? bodies.count : nil
            if isBody { bodies.append(outline) }
            for (start, end) in zip(outline, outline.dropFirst() + [outline[0]]) { add(start, end, body: body) }
        }

        let wallEntries = entries.filter { $0.roomType == .wall }
        for wall in wallEntries { addOutline(wall.coordinates, isBody: true) }
        for door in entries where door.roomType == .door && !door.isShown {
            // A closed door is whole, whatever stands open next to it.
            guard door.coordinates.count >= 3 else { continue }
            let body = bodies.count
            bodies.append(door.coordinates)
            for (start, end) in zip(door.coordinates, door.coordinates.dropFirst() + [door.coordinates[0]]) {
                segments.append(Segment(start: start, end: end, body: body))
            }
        }
        let sightLines = walls.filter { $0.sightRestriction != .none && !($0.doorType != .none && $0.doorState == .open) }
        for wall in sightLines { add(wall.start, wall.end, body: nil) }
        // A map with rooms but no drawn walls: the outlines of its rooms are the walls.
        if wallEntries.isEmpty, walls.isEmpty {
            for room in entries where room.isRoom { addOutline(room.coordinates, isBody: false) }
        }
        self.segments = segments
        self.bodies = bodies

        // Who sees in the dark. This needs the walls, so it comes last.
        let range = CGFloat(CharacterVision.rangeMeters) * meter
        seers = pins.compactMap { pin in
            guard pin.isPlayer, pin.isShown, pin.sight != .normal else { return nil }
            let eye = position(of: pin)
            let isAnyLightInSight = sources.contains { source in
                source.radius > 0 && hypot(source.position.x - eye.x, source.position.y - eye.y) <= range
                    && sees(source.position, from: eye)
            }
            guard pin.sight == .dark || isAnyLightInSight else { return nil }
            return Seer(pinId: pin.id, position: eye, range: range)
        }
    }

    // MARK: - Sight in the dark

    /// Whether a point can be seen: lit, or in the dark sight of one of the party pins `viewers`; `nil` for any of them.
    public func isVisible(_ point: CGPoint, to viewers: Set<UUID>? = nil) -> Bool {
        isLit(point) || isSeenInDark(point, by: viewers)
    }

    /// Whether one of the party pins `viewers` (any of them for `nil`) sees a point in the dark, lit or not.
    public func isSeenInDark(_ point: CGPoint, by viewers: Set<UUID>? = nil) -> Bool {
        seers(of: viewers).contains { seer in
            hypot(point.x - seer.position.x, point.y - seer.position.y) <= seer.range && sees(point, from: seer.position)
        }
    }

    private func seers(of viewers: Set<UUID>?) -> [Seer] {
        guard let viewers else { return seers }
        return seers.filter { viewers.contains($0.pinId) }
    }

    /// The ground the dark sight of the pins `viewers` covers, one outline each; `nil` for every pin of the party.
    public func sightInDark(of viewers: Set<UUID>? = nil) -> [[CGPoint]] {
        seers(of: viewers)
            .map { outline(of: Source(position: $0.position, radius: $0.range, isRemembered: false)) }
            .filter { $0.count >= 3 }
    }

    // MARK: - Light

    /// How bright it is at a share of the radius: full around the source, then an exponential fall to black at the edge.
    public static func brightness(at share: Double) -> Double {
        let inner = 0.15
        let steepness = 3.0
        guard share > inner else { return 1 }
        guard share < 1 else { return 0 }
        let along = (share - inner) / (1 - inner)
        let edge = exp(-steepness)
        return (exp(-steepness * along * along) - edge) / (1 - edge)
    }

    /// Whether light falls on a point for the players: inside a radius with nothing in between, or on an open hex cell. What
    /// only a light of the map reaches counts where a player's pin can see it.
    public func isLit(_ point: CGPoint) -> Bool {
        if isHexMap { return openCells.contains { $0.contains(point) } }
        return sources.contains { isLit(point, by: $0) && (!$0.needsSight || isSeen(point)) }
    }

    /// How bright a point is for the players, 0 in the dark.
    public func brightness(of point: CGPoint) -> Double {
        if isHexMap { return isLit(point) ? 1 : 0 }
        let isSeen = isSeen(point)
        return sources.reduce(0) { dark, source in
            guard isLit(point, by: source), !source.needsSight || isSeen else { return dark }
            let share = hypot(point.x - source.position.x, point.y - source.position.y) / source.radius
            return 1 - (1 - dark) * (1 - Self.brightness(at: share))
        }
    }

    /// How much of a point's light is the warm light of a candle or torch, 0 where none falls; the strongest of them counts.
    public func warmth(of point: CGPoint) -> Double {
        guard !isHexMap else { return 0 }
        let isSeen = isSeen(point)
        return sources.reduce(0) { warmest, source in
            guard source.isFlame, isLit(point, by: source), !source.needsSight || isSeen else { return warmest }
            return max(warmest, Self.brightness(at: hypot(point.x - source.position.x, point.y - source.position.y) / source.radius))
        }
    }

    private func isLit(_ point: CGPoint, by source: Source) -> Bool {
        guard source.radius > 0, hypot(point.x - source.position.x, point.y - source.position.y) <= source.radius else { return false }
        return sees(point, from: source.position)
    }

    /// Whether nothing stands between two points, however far apart.
    func sees(_ point: CGPoint, from origin: CGPoint) -> Bool {
        let distance = hypot(point.x - origin.x, point.y - origin.y)
        guard distance > 0 else { return true }
        let direction = CGVector(dx: (point.x - origin.x) / distance, dy: (point.y - origin.y) / distance)
        let around = bodies(around: origin)
        // Something standing against a wall, or a little inside it, is still seen.
        let slack = meter * Self.wallDepthMeters
        return !segments.contains { segment in
            if let body = segment.body, around.contains(body) { return false }
            guard let hit = Self.hit(from: origin, along: direction, segment.start, segment.end) else { return false }
            return hit < distance - slack
        }
    }

    /// Whether a player's pin has a clear line to a point.
    private func isSeen(_ point: CGPoint) -> Bool {
        eyes.contains { sees(point, from: $0) }
    }

    /// What the players' pins see, one outline each, however far: a light of the map counts only inside them. Empty when no
    /// light asks for it.
    public func sightOutlines() -> [[CGPoint]] {
        guard sources.contains(where: \.needsSight) else { return [] }
        let far = hypot(canvas.width, canvas.height)
        return eyes.map { outline(of: Source(position: $0, radius: far, isRemembered: false)) }.filter { $0.count >= 3 }
    }

    /// The wall polygons a source stands in: a pin put a little into a wall still shines.
    private func bodies(around position: CGPoint) -> Set<Int> {
        Set(bodies.indices.filter { Self.contains(bodies[$0], position) })
    }

    /// The outline of what one source lights: a ray to every corner near it and a fan in between, each as far as the first
    /// wall and a little into it.
    public func outline(of source: Source) -> [CGPoint] {
        guard source.radius > 0, !isHexMap else { return [] }
        let around = bodies(around: source.position)
        let reach = source.radius
        let near = segments.filter { segment in
            if let body = segment.body, around.contains(body) { return false }
            return MapSettlementGeometry.distance(from: source.position, toSegment: segment.start, segment.end) <= reach
        }
        var angles = (0..<180).map { Double($0) / 180 * 2 * .pi - .pi }
        for segment in near {
            for corner in [segment.start, segment.end] where hypot(corner.x - source.position.x, corner.y - source.position.y) <= reach {
                let angle = atan2(corner.y - source.position.y, corner.x - source.position.x)
                angles += [angle - 0.001, angle + 0.001]
            }
        }
        angles.sort()
        let depth = meter * Self.wallDepthMeters
        return angles.map { angle in
            let direction = CGVector(dx: cos(angle), dy: sin(angle))
            var first = reach
            var body: Int?
            var second = CGFloat.infinity
            for segment in near {
                guard let hit = Self.hit(from: source.position, along: direction, segment.start, segment.end) else { continue }
                if hit < first {
                    second = first
                    first = hit
                    body = segment.body
                } else if hit > first + 0.001, hit < second {
                    second = hit
                }
            }
            // Into a wall that has a thickness, but not out of its far side.
            let length = body == nil ? first : min(first + depth, second, reach)
            return CGPoint(x: source.position.x + direction.dx * length, y: source.position.y + direction.dy * length)
        }
    }

    // MARK: - Hex maps

    /// The cell each position stands on and the cells next to it.
    private static func ring(around positions: [CGPoint], cells: [MapEntryModel]) -> [MapEntryModel] {
        var open: Set<UUID> = []
        for position in positions {
            guard let home = cells.first(where: { $0.contains(position) }) else { continue }
            let center = home.center
            let distances = cells.map { hypot($0.center.x - center.x, $0.center.y - center.y) }
            let spacing = distances.filter { $0 > 1 }.min() ?? 0
            for (cell, distance) in zip(cells, distances) where distance <= spacing * 1.25 { open.insert(cell.id) }
        }
        return cells.filter { open.contains($0.id) }
    }

    // MARK: - Geometry

    public static func contains(_ polygon: [CGPoint], _ point: CGPoint) -> Bool {
        MapSettlementGeometry.contains(polygon, point)
    }

    /// How far along a ray the segment is met; `nil` when it is not.
    private static func hit(from origin: CGPoint, along direction: CGVector, _ start: CGPoint, _ end: CGPoint) -> CGFloat? {
        let side = CGVector(dx: end.x - start.x, dy: end.y - start.y)
        let cross = direction.dx * side.dy - direction.dy * side.dx
        guard abs(cross) > 1e-9 else { return nil }
        let offset = CGVector(dx: start.x - origin.x, dy: start.y - origin.y)
        let distance = (offset.dx * side.dy - offset.dy * side.dx) / cross
        let share = (offset.dx * direction.dy - offset.dy * direction.dx) / cross
        return distance >= 0 && share >= -1e-6 && share <= 1 + 1e-6 ? distance : nil
    }

    /// A polygon pushed out from its middle, so that an opening also cuts a wall a little thicker than itself.
    private static func grown(_ polygon: [CGPoint], by margin: CGFloat) -> [CGPoint] {
        guard polygon.count >= 3 else { return [] }
        let middle = CGPoint(
            x: polygon.reduce(0) { $0 + $1.x } / CGFloat(polygon.count), y: polygon.reduce(0) { $0 + $1.y } / CGFloat(polygon.count)
        )
        return polygon.map { point in
            let length = hypot(point.x - middle.x, point.y - middle.y)
            guard length > 0 else { return point }
            return CGPoint(x: point.x + (point.x - middle.x) / length * margin, y: point.y + (point.y - middle.y) / length * margin)
        }
    }

    /// The pieces of a segment that lie outside every opening.
    private static func cut(_ start: CGPoint, _ end: CGPoint, by openings: [[CGPoint]]) -> [(CGPoint, CGPoint)] {
        var pieces = [(start, end)]
        for opening in openings {
            pieces = pieces.flatMap { piece -> [(CGPoint, CGPoint)] in
                let (from, to) = piece
                func at(_ share: Double) -> CGPoint {
                    CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
                }
                var shares = [0.0, 1.0]
                for (a, b) in zip(opening, opening.dropFirst() + [opening[0]]) {
                    if let share = MapSettlementGeometry.crossing(from, to, a, b) { shares.append(share) }
                }
                shares.sort()
                return zip(shares, shares.dropFirst()).compactMap { low, high in
                    guard high - low > 1e-6, !contains(opening, at((low + high) / 2)) else { return nil }
                    return (at(low), at(high))
                }
            }
        }
        return pieces
    }
}
