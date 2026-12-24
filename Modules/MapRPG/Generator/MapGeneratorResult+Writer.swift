// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG

extension MapGeneratorResult {
    /// What the writing model is asked: the place, and every numbered room with its purpose and the purposes next to it.
    /// Corridors and tunnels keep the generator's own texts.
    func writerRequest(language: String) -> MapRoomWriterRequest {
        let rooms = rooms.compactMap { room -> MapRoomWriterRequest.Room? in
            guard let number = room.number, let kind = room.kind else { return nil }
            let neighbors = room.exits.compactMap { exit in self.room(exit.roomId)?.kind?.englishName }
            return MapRoomWriterRequest.Room(
                number: number,
                kind: kind.englishName,
                floor: picture.storyLabels.isEmpty ? "" : Self.englishFloor(room.story),
                neighbors: Array(Set(neighbors)).sorted(),
                furniture: room.furniture.countedEnglishNames
            )
        }
        return MapRoomWriterRequest(
            place: settings.purpose.englishName,
            structure: settings.structure == .building ? "building" : settings.structure == .dungeon ? "dungeon" : "cave",
            condition: settings.condition.englishName,
            idea: settings.idea,
            language: language,
            rooms: rooms,
            setting: settings.period.englishName
        )
    }

    private static func englishFloor(_ story: Int) -> String {
        switch story {
        case ..<0: "cellar"
        case 0: "ground floor"
        default: "upper floor"
        }
    }

    /// The result with the names and descriptions the model wrote. A room it did not describe keeps the generator's text.
    func applying(_ written: MapRoomWriterResult) -> MapGeneratorResult {
        var result = self
        if let title = written.title { result.title = title }
        if let summary = written.summary { result.summary = summary }
        for index in result.rooms.indices {
            guard let number = result.rooms[index].number, let room = written.rooms[number] else { continue }
            result.rooms[index].title = room.name
            result.rooms[index].text = room.text
            if !room.inventory.isEmpty { result.rooms[index].inventory = room.inventory }
        }
        return result
    }
}


extension [MapFurnitureKind] {
    /// "2 beds", "1 chest": the kinds with how many there are of each, in a fixed order.
    var countedEnglishNames: [String] {
        let counts = Dictionary(grouping: self, by: \.rawValue).mapValues(\.count)
        return counts.keys.sorted().compactMap { raw -> String? in
            guard let kind = MapFurnitureKind(rawValue: raw), let count = counts[raw] else { return nil }
            return count == 1 ? "1 \(kind.englishName)" : "\(count) \(kind.englishName)s"
        }
    }
}

extension MapFurnitureKind {
    var englishName: String {
        switch self {
        case .table: "table"
        case .roundTable: "round table"
        case .chair: "chair"
        case .bench: "bench"
        case .bed: "bed"
        case .chest: "chest"
        case .bookcase: "bookcase"
        case .counter: "counter"
        case .altar: "altar"
        case .barrel: "barrel"
        case .sarcophagus: "sarcophagus"
        case .throne: "throne"
        case .carpet: "carpet"
        case .cupboard: "cupboard"
        case .shelf: "shelf"
        case .fireplace: "fireplace"
        case .stove: "stove"
        case .cauldron: "cauldron"
        case .washstand: "washstand"
        case .toilet: "toilet"
        case .bathtub: "bathtub"
        case .step: "step"
        case .strawSack: "straw sack"
        case .childBed: "child's bed"
        case .doubleBed: "double bed"
        case .bunkBed: "bunk bed"
        case .canopyBed: "canopy bed"
        case .hammock: "hammock"
        case .cradle: "cradle"
        case .smallTable: "small table"
        case .longTable: "long table"
        case .desk: "writing desk"
        case .workbench: "workbench"
        case .smallRoundTable: "small round table"
        case .stool: "stool"
        case .armchair: "armchair"
        case .wardrobe: "wardrobe"
        case .dresser: "dresser"
        case .wallShelf: "wall shelf"
        case .weaponRack: "weapon rack"
        case .roundCarpet: "round carpet"
        case .runner: "runner"
        case .furRug: "fur rug"
        case .coffer: "small chest"
        case .largeChest: "large chest"
        case .crate: "crate"
        case .keg: "keg"
        case .largeBarrel: "large barrel"
        case .ladder: "ladder"
        default: spec?.englishName ?? "piece of furniture"
        }
    }
}

#endif
