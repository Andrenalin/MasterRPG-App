// @copyright André Trettin

import Foundation

/// Finds the sections that describe the rooms of one level: the key of a map.
///
/// Two kinds of title lead there. A level ("Erdgeschoss", "Erste Etage", "5. Stock", "Hauptdeck")
/// is a map of its own, and its rooms may be paragraphs of the section or sections after it. A
/// room key ("1. Eingangshalle", "A1 Haupthöhle", "12 Die Schuppen") is a room of the level
/// before it; rooms without a level title are one map when there are enough of them.
enum AdventureMapRules {
    /// Rooms of a map that no level title leads.
    static let minimumRooms = 3

    enum Role: Equatable {
        case level
        case room(prefix: String, number: Int)
        case other
    }

    /// "Durchgang zu Ebene 2", "Treppe zum Keller": a way to a level, not the level.
    private static let passageWords: Set<String> = ["zu", "zum", "zur", "nach", "to", "von", "vom", "aus", "from"]

    private static let levelContains = ["geschoss", "etage", "untergrund"]
    private static let levelPrefixes = ["stock", "keller", "ebene", "level", "floor", "basement", "cellar", "souterrain", "dachboden"]
    private static let levelSuffixes = ["deck"]

    /// A level has a short title. A longer one is the cover ("… sechs Stockwerke für …") or the labels
    /// of a map that were read as a title.
    static let maximumLevelTitleWords = 6
    /// Room numbers that start again begin at this number or below.
    static let restartNumber = 2
    /// Numbered rooms go on after at most this many sections that are no rooms (headings inside the key).
    static let maximumSectionsBetween = 2

    static func role(of title: String) -> Role {
        let folded = AdventureStatBlockRules.fold(title)
        let words = folded.split { !$0.isLetter }.map(String.init)
        let isLevel = title.split(separator: " ").count <= maximumLevelTitleWords && Set(words).isDisjoint(with: passageWords) && words.contains { word in
            levelContains.contains { word.contains($0) }
                || levelPrefixes.contains { word.hasPrefix($0) }
                || (word.count >= 6 && levelSuffixes.contains { word.hasSuffix($0) })
                || word == "dach"
        }
        if isLevel { return .level }
        // "1. Eingang", "A1 Haupthöhle", "9+10. Die Unterrichtsräume".
        if let match = title.prefixMatch(of: /\s*([A-Za-z]{0,2})\s?(\d{1,3})(?:[+&\/,\-–]\d{1,3})?[A-Za-z]?\s*[.):\-–]?\s+\p{L}/) {
            return .room(prefix: String(match.1).uppercased(), number: Int(match.2) ?? 0)
        }
        if let match = folded.prefixMatch(of: /\s*(raum|zimmer|room|area|bereich|ort|location)\s+(\d{1,3})\b/) {
            return .room(prefix: String(match.1), number: Int(match.2) ?? 0)
        }
        // A heading without text of its own is joined with the next title ("Blutechsen-Quartiere –
        // 4 - Fressplatte"): the room is the last part.
        if let last = roomPart(of: title), last != title, case .room(let prefix, let number) = role(of: last) {
            return .room(prefix: prefix, number: number)
        }
        return .other
    }

    /// The last part of a title joined from several (" – "), or `nil` when it is one title.
    static func roomPart(of title: String) -> String? {
        let parts = title.components(separatedBy: " – ")
        guard parts.count > 1, let last = parts.last?.trimmingCharacters(in: .whitespaces), !last.isEmpty else { return nil }
        return last
    }

    /// The name of a room whose title is `title`: a joined title is named by its room part.
    static func roomName(of title: String) -> String {
        guard title.prefixMatch(of: /\s*([A-Za-z]{0,2})\s?(\d{1,3})/) == nil, let last = roomPart(of: title) else { return title }
        return last
    }

    static func groups(in sections: [AdventureTextSection]) -> [AdventureMapGroup] {
        var groups: [AdventureMapGroup] = []
        var current: AdventureMapGroup?
        var lastRoom: (prefix: String, number: Int)?
        var rooms = 0
        var hasLevel = false
        /// Sections that are no rooms since the last room, while the next room may still go on.
        var between = 0

        func close() {
            between = 0
            if let group = current, hasLevel || rooms >= minimumRooms {
                var closed = group
                closed.evidence = hasLevel ? ["level title"] : ["\(rooms) rooms numbered in a row"]
                if !hasLevel, let prefix = lastRoom?.prefix, !prefix.isEmpty { closed.name = prefix }
                groups.append(closed)
            }
            current = nil
            lastRoom = nil
            rooms = 0
            hasLevel = false
        }

        for (index, section) in sections.enumerated() {
            switch role(of: section.title) {
            case .level:
                close()
                current = AdventureMapGroup(name: section.title, sectionIndices: [index], evidence: [])
                hasLevel = true
            case .room(let prefix, let number):
                // Numbers that start again (or a new letter) are the rooms of the next level. A number
                // that only repeats or steps back by a little is a misread ("5", "5" for 5 and 6).
                if let last = lastRoom, last.prefix != prefix || (number < last.number && number <= restartNumber) { close() }
                // After other sections only the next numbers go on ("3 - Haupthalle", "Blutechsen-Quartiere",
                // "4 - Fressplatte").
                if between > 0, let last = lastRoom, !(last.number + 1...last.number + 2).contains(number) { close() }
                between = 0
                if current == nil { current = AdventureMapGroup(name: nil, sectionIndices: [], evidence: []) }
                current?.sectionIndices.append(index)
                lastRoom = (prefix, number)
                rooms += 1
            case .other:
                // The rooms of one area ("A2 … A5", "A10 … A13") go on after other sections; rooms that
                // only have a number go on after at most `maximumSectionsBetween` others, when the next
                // number follows (a heading inside the key); otherwise they end at the first section that is none.
                guard let last = lastRoom else { close(); break }
                if last.prefix.isEmpty {
                    between += 1
                    if between > maximumSectionsBetween { close() }
                }
            }
        }
        close()
        return groups
    }
}
