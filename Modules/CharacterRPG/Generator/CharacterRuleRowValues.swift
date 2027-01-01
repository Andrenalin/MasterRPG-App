// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// The values the text of a Table row writes, as books set them: "WB: +2, Besonderes: Initiative -2, D, Preis: 8GM" in the
/// cells of a price table, "Preis: 650GM ZB: +0 Dauer: Augenblicklich …" at the start of a spell, or a line for each.
enum CharacterRuleRowValues {
    struct Value: Equatable, Sendable {
        /// The name in front of it; empty for a cell that lost the name of its column ("D").
        var name: String
        var value: String
    }

    /// A name of the rows as the review lists it: whether the entries get it, and under which name.
    struct Column: Equatable, Identifiable, Sendable {
        /// The name as the rows write it; empty for the values without one.
        var found: String
        var name: String
        var isOn: Bool
        /// How many rows have it.
        var count: Int
        var example: String

        var id: String { found.lowercased() }
    }

    /// What stands in front of the values of a row: "Zauber, Heiler 10:" or "Weiß 10, Grau 8".
    struct Header: Equatable, Sendable {
        /// The words before the classes ("Zauber"); empty without any.
        var type: String
        var classes: [CharacterRuleRun.Requirement]
    }

    /// The values of a row in their order, those after its header. A line counts when it starts with a name and a colon
    /// (or "="), or with the short codes of unnamed cells before one; the other lines are the words of the entry.
    static func values(in content: String) -> [Value] {
        let start = header(of: content)?.end ?? content.startIndex
        return content[start...].split(whereSeparator: \.isNewline).flatMap { values(inLine: String($0)) }
    }

    /// The header of a row, and where it ends: the first line up to a colon, or all of it, when it is a list of words and
    /// then classes with their levels. `nil` for a line without such a class.
    static func header(of content: String) -> (header: Header, end: String.Index)? {
        guard let line = content.split(whereSeparator: \.isNewline).first else { return nil }
        let colon = line.firstIndex(of: ":")
        var types: [String] = []
        var classes: [CharacterRuleRun.Requirement] = []
        for part in line[..<(colon ?? line.endIndex)].split(separator: ",") {
            let part = part.trimmingCharacters(in: .whitespaces)
            if let match = part.wholeMatch(of: #/(\p{L}[\p{L}\p{M}]{2,}\.?)\s+(\d{1,2})\s*(?:\(\s*([IVX]+|\d{1,2})\s*\))?/#),
               let level = Int(match.2), !levelWords.contains(match.1.lowercased()) {
                classes.append(.init(
                    name: String(match.1), level: level, maximumRank: match.3.flatMap { RuleTableText.rank(String($0)) } ?? 1
                ))
            } else if classes.isEmpty, part.wholeMatch(of: #/\p{L}[\p{L}\p{M}\-]*(?: \p{L}[\p{L}\p{M}\-]*)?/#) != nil {
                types.append(part)
            } else {
                return nil
            }
        }
        guard !classes.isEmpty else { return nil }
        let end = colon.map { content.index(after: $0) } ?? line.endIndex
        return (Header(type: types.joined(separator: ", "), classes: classes), end)
    }

    /// "Stufe 3" is the level of the entry, not a class.
    private static let levelWords: Set<String> = ["stufe", "level", "grad", "rang", "ระดับ"]

    /// The names of the rows of `tables`, each once, in the order they appear. A long value ("Effekt: …") is text of the
    /// entry rather than a value, and a name that one row alone of its Table has is mostly a word of its text: both start
    /// switched off.
    static func columns(of tables: [[[Value]]]) -> [Column] {
        var order: [String] = []
        var written: [String: String] = [:]
        var found: [String: [String]] = [:]
        var counts: [String: Int] = [:]
        // The names that are no one-off in at least one Table.
        var repeated = Set<String>()
        for rows in tables {
            var inTable: [String: Int] = [:]
            for row in rows {
                var seen = Set<String>()
                for value in row {
                    let key = value.name.lowercased()
                    if written[key] == nil {
                        written[key] = value.name
                        order.append(key)
                    }
                    found[key, default: []].append(value.value)
                    if seen.insert(key).inserted { inTable[key, default: 0] += 1 }
                }
            }
            for (key, count) in inTable {
                counts[key, default: 0] += count
                if count >= min(2, rows.count) { repeated.insert(key) }
            }
        }
        return order.map { key in
            let values = found[key, default: []]
            let lengths = values.map(\.count).sorted()
            let isShort = lengths[lengths.count / 2] <= longestValue
            let name = written[key, default: ""]
            return Column(
                found: name, name: name, isOn: isShort && repeated.contains(key),
                count: counts[key, default: 0], example: values.first.map { String($0.prefix(longestValue)) } ?? ""
            )
        }
    }

    /// Where the values of `content` stand, each with the id of its column, to mark them in an example. A value that is
    /// not found as it was read leaves only its name marked.
    static func ranges(in content: String) -> [(column: String, range: Range<String.Index>)] {
        var found: [(column: String, range: Range<String.Index>)] = []
        var cursor = header(of: content)?.end ?? content.startIndex
        for value in values(in: content) {
            guard let range = range(of: value, in: content, from: cursor) else { continue }
            found.append((value.name.lowercased(), range))
            cursor = range.upperBound
        }
        return found
    }

    private static func range(of value: Value, in content: String, from start: String.Index) -> Range<String.Index>? {
        let isGap: (Character) -> Bool = { $0.isWhitespace || $0 == "*" }
        guard !value.name.isEmpty else {
            // A code stands alone between the commas of its cell list ("+1, D, …").
            var cursor = start
            while let range = content.range(of: value.value, range: cursor..<content.endIndex) {
                let before = content[..<range.lowerBound].last { !isGap($0) }
                let after = content[range.upperBound...].first { !isGap($0) }
                let startsAlone = range.lowerBound == content.startIndex || before == "," || content[content.index(before: range.lowerBound)].isNewline
                if startsAlone, after == nil || after == "," { return range }
                cursor = range.upperBound
            }
            return nil
        }
        var cursor = start
        while let name = content.range(of: value.name, range: cursor..<content.endIndex) {
            cursor = name.upperBound
            guard let colon = content[name.upperBound...].firstIndex(where: { !isGap($0) }),
                  content[colon] == ":" || content[colon] == "=" else { continue }
            let afterColon = content.index(after: colon)
            if let text = content.range(of: value.value, range: afterColon..<content.endIndex),
               content[afterColon..<text.lowerBound].allSatisfy(isGap) {
                return name.lowerBound..<text.upperBound
            }
            return name.lowerBound..<afterColon
        }
        return nil
    }

    /// The lines "name: value" an entry gets from the `values` of its row, as `columns` say.
    static func lines(of values: [Value], columns: [Column]) -> [String] {
        pairs(of: values, columns: columns).map { "\($0.name): \($0.value)" }
    }

    /// The values an entry gets from those of its row, under the names `columns` give them; several of one name joined.
    static func pairs(of values: [Value], columns: [Column]) -> [Value] {
        let columns = Dictionary(columns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var order: [String] = []
        var joined: [String: [String]] = [:]
        for value in values {
            guard let column = columns[value.name.lowercased()], column.isOn else { continue }
            let name = column.name.trimmingCharacters(in: CharacterSet(charactersIn: ":= ").union(.newlines))
            guard !name.isEmpty else { continue }
            if joined[name] == nil { order.append(name) }
            joined[name, default: []].append(value.value)
        }
        return order.map { Value(name: $0, value: joined[$0, default: []].joined(separator: ", ")) }
    }

    private static let longestValue = 60

    private static func values(inLine line: String) -> [Value] {
        // A line with a link is no value: its address has a colon of its own.
        guard !line.contains("](") else { return [] }
        var rest = Substring(line.replacing("**", with: ""))
        var values: [Value] = []
        while let code = rest.prefixMatch(of: #/\s*(\p{Lu}{1,2}),\s+/#) {
            values.append(Value(name: "", value: String(code.1)))
            rest = rest[code.range.upperBound...]
        }
        guard let first = rest.prefixMatch(of: #/\s*[-•*]?\s*(\p{L}[\p{L}\p{M}\-\./]*(?: [\p{L}\p{M}\-\./]+){0,2})\s*[:=]/#) else {
            return []
        }
        var name = String(first.1)
        rest = rest[first.range.upperBound...]
        // Further names in the same line are single words ("… 650GM ZB: +0 Dauer: …").
        while let next = rest.firstMatch(of: #/\s(\p{L}[\p{L}\p{M}\-\./]*):(?=\s)/#) {
            values += named(name, String(rest[..<next.range.lowerBound]))
            name = String(next.1)
            rest = rest[next.range.upperBound...]
        }
        return values + named(name, String(rest))
    }

    /// The value of `name`, and the unnamed codes that follow it in its cell list ("+1, D").
    private static func named(_ name: String, _ text: String) -> [Value] {
        var parts = text.split(separator: ", ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ", ").union(.whitespaces)) }
            .filter { !$0.isEmpty }
        var codes: [Value] = []
        while parts.count > 1, let last = parts.last, last.wholeMatch(of: #/\p{Lu}{1,2}/#) != nil {
            codes.insert(Value(name: "", value: last), at: 0)
            parts.removeLast()
        }
        guard !parts.isEmpty else { return codes }
        return [Value(name: name, value: parts.joined(separator: ", "))] + codes
    }
}

#endif
