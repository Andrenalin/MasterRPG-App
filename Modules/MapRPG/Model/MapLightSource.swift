// @copyright André Trettin

import CoreGraphics
import Foundation

// Furniture that gives light: candles, torches, lanterns, fires and lamps. A light that burns lights the ground around it in
// the flashlight mode, for whoever can see it.

public extension MapFurnitureKind {
    /// How far the piece shines while it burns, in meters; `nil` for a piece that gives no light.
    var lightMeters: Double? {
        switch self {
        case .candle: MapPinLight.candle.meters
        case .deskLamp: 3
        case .candelabrum, .forge: 4
        case .wallTorch: MapPinLight.torch.meters
        case .brazier: 5
        case .fireplace, .floorLamp: 6
        case .lightPanel: 8
        case .lantern: MapPinLight.lantern.meters
        default: nil
        }
    }
}

extension MapFurnitureKind {
    /// Candles and torches, whose light is warm.
    var isFlameLight: Bool {
        switch self {
        case .candle, .candelabrum, .wallTorch: true
        default: false
        }
    }
}

public extension MapEntryModel {
    var isLightSource: Bool { roomType == .furniture && furnitureKind?.lightMeters != nil }

    /// A light that burns. A piece of furniture has no reveal state of its own, so `isShown` holds it, as it holds whether a
    /// door is open: it is saved, merged, sent to the players with the live state and undone like the reveal of a room.
    var isBurning: Bool { isLightSource && isShown }
}

/// Who may switch the lights of a map in a running game, on the 2D map and on the 3D table.
public enum MapLightViewer: Equatable, Sendable {
    /// The game master, who switches every light.
    case gameMaster
    /// The host of a Solo Game, who plays: the lights next to a pin of the party.
    case party
    /// A player: the lights their own pin stands next to.
    case player(pinId: UUID?)
    /// Nobody, such as a shared screen.
    case nobody
}

/// What a player sends to the game master to light or put out a light: which one, and with which pin.
struct MapLightSwitch: Codable, Sendable {
    var entryId: UUID
    var pinId: UUID
}

public extension MapModel {
    /// How near a pin has to stand to a light to light it or put it out, in meters from the piece's side.
    static let lightReachMeters = 1.5

    /// The lights one of the pins `pins` can reach: near enough, and with no wall or closed door between.
    func lightsInReach(of pins: [MapPinModel], entries: [MapEntryModel]? = nil) -> [UUID] {
        let entries = entries ?? self.entries
        let lights = entries.filter(\.isLightSource)
        guard !lights.isEmpty, !pins.isEmpty else { return [] }
        let canvas = CGSize(width: width, height: height)
        let meter = MapLighting.meter(pixelsPerMeter: pixelsPerMeter, canvas: canvas)
        let lighting = MapLighting(entries: entries, walls: walls, pins: [], canvas: canvas, pixelsPerMeter: pixelsPerMeter)
        return lights.filter { light in
            guard let bounds = light.coordinates.bounds else { return false }
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            let reach = max(bounds.width, bounds.height) / 2 + meter * Self.lightReachMeters
            return pins.contains { pin in
                hypot(pin.location.x - center.x, pin.location.y - center.y) <= reach && lighting.sees(center, from: pin.location)
            }
        }.map(\.id)
    }

    /// The lights `viewer` may light or put out. Lights are only switched in the flashlight mode. `entries` and `pins` are
    /// the ones the screen shows, which may be ahead of the map's.
    func switchableLights(for viewer: MapLightViewer, entries: [MapEntryModel], pins: [MapPinModel]) -> [MapEntryModel] {
        guard isFlashlightOn else { return [] }
        let lights = entries.filter(\.isLightSource)
        let party: [MapPinModel]
        switch viewer {
        case .gameMaster: return lights
        case .party: party = pins.filter { $0.isPlayer && $0.isShown }
        case let .player(pinId): party = pins.filter { $0.isControlled(by: pinId) }
        case .nobody: return []
        }
        let reached = Set(lightsInReach(of: party, entries: entries))
        return lights.filter { reached.contains($0.id) }
    }
}
