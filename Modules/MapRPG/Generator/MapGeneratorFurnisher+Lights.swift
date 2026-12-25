// @copyright André Trettin

import Foundation

// The candles, torches, lanterns and lamps of the rooms, and which of them burn when a map is made.

extension MapGeneratorFurnisher {
    /// The lights a room gets besides its furniture; its fires are part of what it holds already.
    static func lights(for kind: MapGeneratorKind, period: MapPeriod) -> [Item] {
        switch period {
        case .fantasy:
            switch kind {
            case .commonRoom, .greatHall, .refectory:
                [piece(.wallTorch, 1...2), piece(.candle, 0...1)]
            case .kitchen, .livingRoom, .diningRoom:
                [piece(.candle, 1...2), piece(.lantern, 0...1)]
            case .bedroom, .masterBedroom, .guestRoom, .servantsQuarters, .study, .acolyteCell, .officerQuarters:
                [piece(.candle, 0...1)]
            case .nave, .chapel, .sanctuary, .sacristy, .shrineChamber, .reliquary:
                [piece(.candle, 1...3)]
            case .guardRoom, .gatehouse, .barracks, .jailerOffice, .backRoom, .countingRoom, .shopFloor, .workshop, .warRoom,
                 .leaderChamber:
                [piece(.lantern, 0...1), piece(.wallTorch, 1...2)]
            case .readingHall, .archive, .scriptorium, .laboratory:
                [piece(.candle, 1...2), piece(.lantern, 0...1)]
            case .stable, .terrace:
                [piece(.lantern, 0...1)]
            default:
                [piece(.wallTorch, 0...2)]
            }
        case .modern:
            switch kind {
            case .bedroom, .masterBedroom, .guestRoom, .study, .executiveOffice:
                [piece(.deskLamp, 1...1)]
            case .pantry, .cellar, .storeroom:
                [piece(.floorLamp, 0...1)]
            default:
                [piece(.floorLamp, 1...2)]
            }
        case .future:
            [piece(.lightPanel, 1...2)]
        }
    }

    /// How likely the lights of a room burn when the map is made: mostly where people live and work, seldom in crypts,
    /// cellars and stores, and never in a place that was left.
    static func litShare(of kind: MapGeneratorKind, condition: MapGeneratorCondition) -> Double {
        guard condition == .intact || condition == .worn else { return 0 }
        return switch kind {
        case .commonRoom, .kitchen, .livingRoom, .diningRoom, .greatHall, .refectory, .guardRoom, .gatehouse, .shopFloor,
             .jailerOffice, .leaderChamber, .nave, .sanctuary, .barRoom, .reception, .openOffice, .messHall, .bridge,
             .commandCenter:
            0.85
        case .cellar, .storeroom, .pantry, .burialChamber, .ossuary, .sarcophagusChamber, .embalmingRoom, .treasury, .vault, .hoard,
             .prisonCell, .oreChamber, .toolStore, .smugglersStash, .lookout, .sealedChamber, .trapRoom, .morgue:
            0.15
        default:
            0.5
        }
    }
}
