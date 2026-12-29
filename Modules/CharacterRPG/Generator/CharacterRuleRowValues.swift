// @copyright André Trettin

#if !os(tvOS)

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

    /// The values of a row in their order. A line counts when it starts with a name and a colon (or "="), or with the
    /// short codes of unnamed cells before one; the other lines are the words of the entry.
    static func values(in content: String) -> [Value] {
        content.split(whereSeparator: \.isNewline).flatMap { values(inLine: String($0)) }
    }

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

    /// The lines "name: value" an entry gets from the `values` of its row, as `columns` say.
    static func lines(of values: [Value], columns: [Column]) -> [String] {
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
        return order.map { "\($0): \(joined[$0, default: []].joined(separator: ", "))" }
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
