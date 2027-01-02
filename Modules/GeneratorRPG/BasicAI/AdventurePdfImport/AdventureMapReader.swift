// @copyright André Trettin

import Foundation

/// A room of a map: the key of the level, as the text of the PDF gives it ("1. Eingangshalle" and what is there).
public struct AdventureMapRoom: Sendable, Equatable {
    public init(name: String, content: String, page: Int, sectionIndex: Int? = nil) {
        self.name = name
        self.content = content
        self.page = page
        self.sectionIndex = sectionIndex
    }

    public internal(set) var name: String
    public internal(set) var content: String
    /// 1-based page the room's text starts on.
    public internal(set) var page: Int
    /// The section of the text the room comes from: its entry in an Adventure links to the room on the Map. A section that
    /// holds several rooms as paragraphs is the section of each of them.
    public internal(set) var sectionIndex: Int?
}

/// A map of the PDF: the picture of a level and the rooms of its key.
///
/// This is what "New Map from PDF" makes a Map of, and what "New Adventure from PDF" hands to the same code: the Map module
/// saves the picture as the background and every room as an entry of the Map.
public struct AdventureMap: Sendable, Equatable {
    public init(
        name: String, description: String = "", rooms: [AdventureMapRoom], page: Int = 1, mapIndex: Int = 0, sectionIndex: Int = 0,
        picture: AdventurePicture, pictureIndex: Int = 0
    ) {
        self.name = name
        self.description = description
        self.rooms = rooms
        self.page = page
        self.mapIndex = mapIndex
        self.sectionIndex = sectionIndex
        self.picture = picture
        self.pictureIndex = pictureIndex
    }

    /// The level ("Die Seeteufel – Hauptdeck"), with the name of the PDF in front when the pictures were named so; the
    /// name of the picture.
    public internal(set) var name: String
    /// The text of the level before its first room (what the level looks like); empty when there is none.
    public internal(set) var description: String
    /// The rooms in the order of the text.
    public internal(set) var rooms: [AdventureMapRoom]
    /// 1-based page the level's text starts on.
    public internal(set) var page: Int
    /// The group of `AdventureClassification.maps` the map comes from.
    public internal(set) var mapIndex: Int
    /// The section whose entry in an Adventure links to the Map: the first one of the level.
    public internal(set) var sectionIndex: Int
    /// The picture of the level: the largest picture the scanner put with the map. The other pictures of the level are
    /// no Map's background.
    public internal(set) var picture: AdventurePicture
    /// Index of `picture` in the pictures it was chosen from.
    public internal(set) var pictureIndex: Int
}

/// Makes the maps of an adventure PDF: a group of rooms that the text phase found (`AdventureMapRules`) with the picture
/// the picture phase put with it. A level without a picture is no map: its rooms stay text of the Adventure.
public enum AdventureMapReader {
    /// The maps of `text`, in the order of the text. `pictures` are the pictures of the same PDF (named already, see
    /// `AdventurePdfPictures.named`).
    public static func maps(in text: AdventureText, classification: AdventureClassification, pictures: [AdventurePicture]) -> [AdventureMap] {
        var maps: [AdventureMap] = []
        for (index, group) in classification.maps.enumerated() {
            guard let first = group.sectionIndices.first, text.sections.indices.contains(first),
                  let chosen = largestPicture(ofMap: index, in: pictures) else { continue }
            let (description, rooms) = rooms(of: group, in: text)
            maps.append(AdventureMap(
                name: chosen.picture.name,
                description: description,
                rooms: rooms,
                page: text.sections[first].firstPage,
                mapIndex: index,
                sectionIndex: first,
                picture: chosen.picture,
                pictureIndex: chosen.index
            ))
        }
        // A picture that is a map but that no group of the text goes with (the level has no title in the text, or the model
        // saw a map): a map of its own, named like the picture, without rooms. Its index is behind those of the groups, so
        // it takes no section away from the Adventure.
        let standalone = Set(pictures.compactMap { picture -> Int? in
            if case .map(let map) = picture.use, map >= classification.maps.count { map } else { nil }
        }).sorted()
        for index in standalone {
            guard let chosen = largestPicture(ofMap: index, in: pictures) else { continue }
            maps.append(AdventureMap(
                name: chosen.picture.name,
                rooms: [],
                page: chosen.picture.page,
                mapIndex: index,
                sectionIndex: chosen.picture.sectionIndex ?? 0,
                picture: chosen.picture,
                pictureIndex: chosen.index
            ))
        }
        // The levels of a tower come in the order of their pictures ("Erdgeschoss", "1. Stock", "2. Stock", "3. Stock" even
        // when the text has no title for the third).
        if !standalone.isEmpty { maps.sort { $0.pictureIndex < $1.pictureIndex } }
        return maps
    }

    /// The pictures put with map `index`: the one that a level name labels, else the one with the most pixels, is the
    /// level's picture.
    static func largestPicture(ofMap index: Int, in pictures: [AdventurePicture]) -> (index: Int, picture: AdventurePicture)? {
        var best: (index: Int, picture: AdventurePicture)?
        for (position, picture) in pictures.enumerated() where picture.use == .map(map: index) {
            if let current = best {
                if current.picture.levelName != nil, picture.levelName == nil { continue }
                let isBetterKind = current.picture.levelName == nil && picture.levelName != nil
                if !isBetterKind, current.picture.pixelArea >= picture.pixelArea { continue }
            }
            best = (position, picture)
        }
        return best
    }

    // MARK: - Rooms

    /// The rooms of a level: each section whose title is a room key is a room; a level title that holds the rooms as
    /// paragraphs ("1. Eingang. Der Raum ist …") gives a room for each paragraph that starts with a key, and the text
    /// before the first one is the description of the level.
    static func rooms(of group: AdventureMapGroup, in text: AdventureText) -> (description: String, rooms: [AdventureMapRoom]) {
        var description: [String] = []
        var rooms: [AdventureMapRoom] = []
        for index in group.sectionIndices where text.sections.indices.contains(index) {
            let section = text.sections[index]
            let title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
            switch AdventureMapRules.role(of: title) {
            case .room:
                rooms.append(AdventureMapRoom(name: AdventureMapRules.roomName(of: title), content: section.content, page: section.firstPage, sectionIndex: index))
            case .level, .other:
                let paragraphs = section.content.components(separatedBy: "\n\n")
                var current: AdventureMapRoom?
                for paragraph in paragraphs where !paragraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if case .room = AdventureMapRules.role(of: paragraph) {
                        if let current { rooms.append(current) }
                        let (name, rest) = split(room: paragraph)
                        current = AdventureMapRoom(name: name, content: rest, page: section.firstPage, sectionIndex: index)
                    } else if var open = current {
                        open.content += open.content.isEmpty ? paragraph : "\n\n" + paragraph
                        current = open
                    } else if group.isInterleaved, !rooms.isEmpty {
                        // In a key the columns split, such a section goes on with the room before it.
                        rooms[rooms.count - 1].content += "\n\n" + paragraph
                    } else {
                        description.append(paragraph)
                    }
                }
                if let current { rooms.append(current) }
            }
        }
        let level = rooms.isEmpty ? ("", unnumberedRooms(of: group, in: text)) : (description.joined(separator: "\n\n"), rooms)
        // The text that goes on after the stat block between the columns is the end of the last room.
        var result = level.1
        if !result.isEmpty {
            for extra in group.extra {
                result[result.count - 1].content += result[result.count - 1].content.isEmpty ? extra.text : "\n\n" + extra.text
            }
        }
        return (level.0, group.isInterleaved ? byNumber(result) : result)
    }

    /// `rooms` in the order of their numbers, when each has one.
    private static func byNumber(_ rooms: [AdventureMapRoom]) -> [AdventureMapRoom] {
        let numbered = rooms.compactMap { room -> (Int, AdventureMapRoom)? in
            if case .room(_, let number) = AdventureMapRules.role(of: room.name) { (number, room) } else { nil }
        }
        guard numbered.count == rooms.count else { return rooms }
        return numbered.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// A level whose text has no room keys ("Erdgeschoss – Empfang" and the one room it describes): the text of each of its
    /// sections is a room named like the section, so the text is the room's entry and not the description of the Map.
    private static func unnumberedRooms(of group: AdventureMapGroup, in text: AdventureText) -> [AdventureMapRoom] {
        group.sectionIndices.compactMap { index in
            guard text.sections.indices.contains(index) else { return nil }
            let section = text.sections[index]
            let content = section.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { return nil }
            let title = section.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return AdventureMapRoom(name: AdventureMapRules.roomName(of: title), content: content, page: section.firstPage, sectionIndex: index)
        }
    }

    /// A paragraph that starts with a room key: the name of the room and the rest of it. The name ends before the first full
    /// stop or colon that follows a word after the key ("1. Eingang. Der Raum" is "1. Eingang"), at the end of the line, or
    /// after `maximumNameWords` words. The key's own stop ("1.") belongs to the name.
    static func split(room paragraph: String) -> (name: String, content: String) {
        let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        var words = 0
        var inWord = false
        var cut = trimmed.endIndex
        for index in trimmed.indices {
            let character = trimmed[index]
            if character.isWhitespace {
                if inWord { words += 1; inWord = false }
                if words >= maximumNameWords || character.isNewline { cut = index; break }
            } else {
                inWord = true
                let next = trimmed.index(after: index)
                if character == "." || character == ":", words >= 1, next == trimmed.endIndex || trimmed[next].isWhitespace {
                    cut = index
                    break
                }
            }
        }
        let separators = CharacterSet(charactersIn: " .:\n")
        let name = String(trimmed[..<cut]).trimmingCharacters(in: separators)
        // The stop that ends the name goes with it; the stop that ends the text stays.
        let rest = String(String(trimmed[cut...]).drop { separators.contains($0.unicodeScalars.first ?? " ") })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (name.isEmpty ? trimmed : name, rest.isEmpty ? trimmed : rest)
    }

    /// A room that a paragraph gives is named by at most this many words (the key counts as one).
    static let maximumNameWords = 6
}
