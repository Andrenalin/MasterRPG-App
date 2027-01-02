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
    /// The pieces of a numbering the columns split are at most this many sections apart, and together they may miss this
    /// many numbers (a title that was not read).
    static let maximumSectionsApart = 5
    static let maximumMissingRooms = 2
    /// A number this far above the last room is none ("200 Gold").
    static let maximumNumberJump = 50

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
        // Words of a map read as a title are no key: a scale ("1 Feld = 1 Meter"), an arrow ("9 runter zu …"). Any other
        // small word may begin a room's name ("6 verwüstetes Gästezimmer").
        if title.prefixMatch(of: /\s*\d{1,3}\s+(?:(?:runter|rauf|hoch|up|down|zu|zur|zum|nach|to)\b|\p{L}+\s*=)/) != nil { return .other }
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

    /// A group of rooms as the sections give it, before it is known whether it is a map.
    private struct Candidate {
        var group: AdventureMapGroup
        var hasLevel: Bool
        var prefix: String
        var numbers: [Int]
    }

    /// Joins neighbouring groups without a level title that are one numbering the reading order split (the columns of a
    /// one-page dungeon read "13, 14 … 9, 10 … 1 … 7"): their numbers do not repeat, and together they run from the start
    /// with at most `maximumMissingRooms` gaps.
    private static func joined(_ candidates: [Candidate]) -> [Candidate] {
        var result: [Candidate] = []
        var start = 0
        while start < candidates.count {
            // The longest run of groups from here that is one numbering.
            var numbers = Set(candidates[start].numbers)
            var end = start
            var next = start + 1
            while next < candidates.count, mayContinue(candidates[next - 1], with: candidates[next], after: numbers, start: candidates[start]),
                  numbers.isDisjoint(with: candidates[next].numbers) {
                numbers.formUnion(candidates[next].numbers)
                if isComplete(numbers) { end = next }
                next += 1
            }
            var merged = candidates[start]
            if end > start {
                let run = candidates[start...end]
                merged.numbers = run.flatMap(\.numbers)
                merged.group.sectionIndices = run.flatMap(\.group.sectionIndices).sorted()
                merged.group.isInterleaved = true
            }
            result.append(merged)
            start = end + 1
        }
        return result
    }

    /// Whether `second` can go on the numbering `numbers` that `start` began. A level title ends it, unless the numbering
    /// began without one and goes straight on under it: the title is then a label of the map read as a heading ("Level 1"
    /// between the rooms 3 and 4).
    private static func mayContinue(_ first: Candidate, with second: Candidate, after numbers: Set<Int>, start: Candidate) -> Bool {
        guard !start.hasLevel, first.prefix == second.prefix,
              let last = first.group.sectionIndices.last, let following = second.group.sectionIndices.first,
              following - last <= maximumSectionsApart else { return false }
        guard second.hasLevel else { return true }
        return !second.numbers.isEmpty && second.numbers.min() == numbers.max().map { $0 + 1 }
    }

    private static func isComplete(_ numbers: Set<Int>) -> Bool {
        guard let low = numbers.min(), let high = numbers.max() else { return false }
        return low <= restartNumber && high - low + 1 - numbers.count <= maximumMissingRooms
    }

    static func groups(in sections: [AdventureTextSection]) -> [AdventureMapGroup] {
        var candidates: [Candidate] = []
        var current: AdventureMapGroup?
        var lastRoom: (prefix: String, number: Int)?
        var numbers: [Int] = []
        var hasLevel = false
        /// Sections that are no rooms since the last room, while the next room may still go on.
        var between = 0

        func close() {
            between = 0
            if let group = current {
                candidates.append(Candidate(group: group, hasLevel: hasLevel, prefix: lastRoom?.prefix ?? "", numbers: numbers))
            }
            current = nil
            lastRoom = nil
            numbers = []
            hasLevel = false
        }

        for (index, section) in sections.enumerated() {
            switch role(of: section.title) {
            case .level:
                close()
                current = AdventureMapGroup(name: section.title, sectionIndices: [index], evidence: [])
                hasLevel = true
            case .room(let prefix, let number):
                if let last = lastRoom, last.prefix == prefix, number > last.number + maximumNumberJump { break }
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
                numbers.append(number)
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
        return joined(candidates).compactMap { candidate in
            guard candidate.hasLevel || candidate.numbers.count >= minimumRooms else { return nil }
            var group = candidate.group
            group.evidence = candidate.hasLevel ? ["level title"] : ["\(candidate.numbers.count) rooms numbered in a row"]
            if !candidate.hasLevel, !candidate.prefix.isEmpty { group.name = candidate.prefix }
            return group
        }
    }
}
