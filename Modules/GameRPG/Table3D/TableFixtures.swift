// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import MapRPG

/// A piece of the map that can be touched on the 3D table: a door, or a candle, torch, lamp or fire.
struct TableFixture: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case door(isOpen: Bool)
        case light(isBurning: Bool, isSwitchable: Bool, furniture: MapFurnitureKind?)
    }

    var id: UUID
    var kind: Kind
    /// The ground plans of the touch volume, in map units: the doorway, and the leaf of an open door.
    var outlines: [[CGPoint]]
    /// How high the volume reaches above the floor, in map units.
    var top: Double
    /// Where the flame of a light stands, in map units, and how high above the floor.
    var flame: CGPoint = .zero
    var flameHeight: Double = 0
    /// A meter in map units.
    var meter: Double = 0
}

/// Which doors and lights of a map the table offers to touch. Larger than what is drawn, so that a finger or a look finds a
/// door seen from its edge and a candle, whatever the walls are lowered to. Pure, so it is tested on iOS.
@MainActor
enum TableFixtures {
    /// The doors the viewer sees; the game master, and the host of a Solo Game, open and close them.
    static func doors(of mapModel: MapModel, visibility: TableStructureVisibility) -> [TableFixture] {
        let canvas = CGSize(width: mapModel.width, height: mapModel.height)
        let hinges = MapDoorShape.hinges(of: mapModel.entries)
        let meter = MapLighting.meter(pixelsPerMeter: mapModel.pixelsPerMeter, canvas: canvas)
        return mapModel.entries.compactMap { entry in
            guard entry.roomType == .door, visibility.isRevealed(entry) else { return nil }
            let hinge = hinges[entry.id] ?? .natural
            guard visibility.isLit(MapDoorShape.outline(of: entry, hinge: hinge)) else { return nil }
            let outlines: [[CGPoint]]
            if let shape = MapDoorShape(coordinates: entry.coordinates, hinge: hinge) {
                let doorway = shape.closedOutline(thickness: shape.length * 0.5)
                outlines = entry.isOpenDoor ? [doorway, shape.openOutline(thickness: shape.length * 0.35)] : [doorway]
            } else {
                outlines = [entry.coordinates]
            }
            let height = MapStructureShape.base(of: entry, forCanvas: canvas) + MapStructureShape.height(of: entry, forCanvas: canvas)
            return TableFixture(id: entry.id, kind: .door(isOpen: entry.isOpenDoor), outlines: outlines, top: height, meter: meter)
        }
    }

    /// The lights that show a flame: those `viewer` may switch, and those that burn where the viewer sees them.
    /// - Parameters:
    ///   - isEditor: whether this is the map editor's table, which switches every light, in the flashlight mode or not.
    static func lights(
        of mapModel: MapModel, viewer: MapLightViewer, isGameMaster: Bool, isEditor: Bool, visibility: TableStructureVisibility
    ) -> [TableFixture] {
        guard isEditor || mapModel.isFlashlightOn else { return [] }
        let canvas = CGSize(width: mapModel.width, height: mapModel.height)
        let meter = MapLighting.meter(pixelsPerMeter: mapModel.pixelsPerMeter, canvas: canvas)
        let lights = mapModel.entries.filter(\.isLightSource)
        guard !lights.isEmpty else { return [] }
        let switchable = Set(
            isEditor
                ? lights.map(\.id)
                : mapModel.switchableLights(for: viewer, entries: mapModel.entries, pins: mapModel.mapPins).map(\.id)
        )
        let lighting = isGameMaster ? nil : mapModel.lighting
        return lights.compactMap { entry in
            guard visibility.isRevealed(entry), let first = entry.coordinates.first else { return nil }
            let bounds = entry.coordinates.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
            let middle = CGPoint(x: bounds.midX, y: bounds.midY)
            let isSwitchable = switchable.contains(entry.id)
            guard isSwitchable || (entry.isBurning && lighting?.isLit(middle) != false) else { return nil }
            let half = max(max(bounds.width, bounds.height) / 2, meter * 0.35)
            let outline = [
                CGPoint(x: middle.x - half, y: middle.y - half), CGPoint(x: middle.x + half, y: middle.y - half),
                CGPoint(x: middle.x + half, y: middle.y + half), CGPoint(x: middle.x - half, y: middle.y + half)
            ]
            let height = MapFurnitureShape.parts(of: entry, forCanvas: canvas).map(\.top).max() ?? 0
            return TableFixture(
                id: entry.id,
                kind: .light(isBurning: entry.isBurning, isSwitchable: isSwitchable, furniture: entry.furnitureKind),
                outlines: [outline],
                top: height + meter * 0.5,
                flame: middle,
                flameHeight: height,
                meter: meter
            )
        }
    }
}

#endif
