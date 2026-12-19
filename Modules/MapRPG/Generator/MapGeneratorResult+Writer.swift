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
                neighbors: Array(Set(neighbors)).sorted()
            )
        }
        return MapRoomWriterRequest(
            place: settings.purpose.englishName,
            structure: settings.structure == .building ? "building" : settings.structure == .dungeon ? "dungeon" : "cave",
            condition: settings.condition.englishName,
            idea: settings.idea,
            language: language,
            rooms: rooms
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
        }
        return result
    }
}

#endif
