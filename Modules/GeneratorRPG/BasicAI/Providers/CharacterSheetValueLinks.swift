// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Phase 5: value links. A number of the reference Character that is calculated from other
/// entries of it (`Lebenskraft` is `Körper` + 10) is calculated here too, but only when the
/// calculation is right: the sheet's own numbers for the entries it links to must give the number
/// the sheet states for this entry. Anything else stays the plain number of the sheet, so a
/// wrong link never reaches the Character. Without a reference Character there are no value
/// links.
///
/// Validation:
/// - the entry and every entry the formula links to are found on the sheet by name, once each;
/// - all of them are numbers (a number or a decimal);
/// - the formula, calculated with those numbers, gives the entry's number (a number entry
///   truncates the result, as the Character does);
/// - the links lead to no circle.
enum CharacterSheetValueLinks {
    @MainActor
    static func apply(to groups: inout [CharacterSheetEntries.GroupEntries], template: CharacterTemplate?) {
        guard let template else { return }
        var formulas: [String: CharacterTemplate.Formula] = [:]
        for section in template.sections {
            for entry in section.entries {
                let key = CharacterSheetVocabulary.key(of: visibleName(entry.name))
                if let formula = entry.formula, !key.isEmpty, formulas[key] == nil { formulas[key] = formula }
            }
        }
        guard !formulas.isEmpty else { return }

        // The sheet's entries by name.
        struct Place: Hashable { let group: Int; let entry: Int }
        var places: [String: [Place]] = [:]
        for groupIndex in groups.indices {
            for entryIndex in groups[groupIndex].entries.indices {
                let key = CharacterSheetVocabulary.key(of: visibleName(groups[groupIndex].entries[entryIndex].name))
                if !key.isEmpty { places[key, default: []].append(Place(group: groupIndex, entry: entryIndex)) }
            }
        }
        func number(at place: Place) -> Double? {
            let entry = groups[place.group].entries[place.entry]
            guard entry.kind == .number || entry.kind == .decimal else { return nil }
            return Double(entry.value)
        }
        func unique(_ name: String) -> Place? {
            let found = places[CharacterSheetVocabulary.key(of: name)] ?? []
            return found.count == 1 ? found[0] : nil
        }

        // Which entry (by id) is calculated from which: for the circle check.
        var accepted: [UUID: [UUID]] = [:]
        func reaches(_ start: UUID, _ target: UUID, seen: inout Set<UUID>) -> Bool {
            guard seen.insert(start).inserted else { return false }
            for next in accepted[start] ?? [] {
                if next == target || reaches(next, target, seen: &seen) { return true }
            }
            return false
        }

        for groupIndex in groups.indices {
            for entryIndex in groups[groupIndex].entries.indices {
                let own = Place(group: groupIndex, entry: entryIndex)
                let entry = groups[groupIndex].entries[entryIndex]
                let key = CharacterSheetVocabulary.key(of: visibleName(entry.name))
                guard let formula = formulas[key], places[key]?.count == 1, let sheetNumber = number(at: own) else { continue }

                var values: [Double] = []
                var references: [UUID] = []
                for name in formula.referenceNames {
                    guard let place = unique(name), place != own, let value = number(at: place) else { break }
                    values.append(value)
                    references.append(groups[place.group].entries[place.entry].id)
                }
                guard references.count == formula.referenceNames.count else { continue }

                var text = formula.text
                for (index, value) in values.enumerated() {
                    text = text.replacingOccurrences(of: "{\(index)}", with: "(\(CharacterSheetFormula.text(of: value)))")
                }
                guard let result = CharacterSheetFormula.evaluate(text),
                      matches(result, sheetNumber, kind: entry.kind) else { continue }

                var seen: Set<UUID> = []
                guard !references.contains(where: { $0 == entry.id || reaches($0, entry.id, seen: &seen) }) else { continue }
                accepted[entry.id] = references
                groups[groupIndex].entries[entryIndex].formula = CharacterImportResult.Formula(text: formula.text, references: references)
            }
        }
    }

    /// A number entry truncates a result (`Int(final)`), a decimal entry compares as numbers.
    static func matches(_ result: Double, _ sheet: Double, kind: CharacterTemplate.ValueKind) -> Bool {
        guard result.isFinite else { return false }
        if kind == .number { return result.rounded(.towardZero) == sheet.rounded(.towardZero) }
        return abs(result - sheet) < 1e-9
    }

    /// The name as a person reads it: the text of a markdown link.
    static func visibleName(_ name: String) -> String {
        if let match = name.firstMatch(of: #/^\[([^\]]*)\]\([^)]*\)$/#) { return String(match.output.1) }
        return name
    }
}

/// The calculation of a formula: numbers, `+ - * /`, parentheses and a minus sign; `|` is a plus
/// (the Character stores a base and a modifier as `base|modifier`). Anything else is no formula.
enum CharacterSheetFormula {
    static func evaluate(_ text: String) -> Double? {
        var parser = Parser(characters: Array(text.replacingOccurrences(of: "|", with: "+")))
        guard let value = parser.expression(), parser.isAtEnd(), value.isFinite else { return nil }
        return value
    }

    /// `value` as the formula text reads it: a point, no exponent.
    static func text(of value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.never).precision(.significantDigits(1...15)))
    }

    private struct Parser {
        let characters: [Character]
        var position = 0

        init(characters: [Character]) { self.characters = characters }

        mutating func skipSpaces() {
            while position < characters.count, characters[position].isWhitespace { position += 1 }
        }

        mutating func isAtEnd() -> Bool {
            skipSpaces()
            return position >= characters.count
        }

        mutating func expression() -> Double? {
            guard var result = term() else { return nil }
            while let op = peek(), op == "+" || op == "-" {
                position += 1
                guard let next = term() else { return nil }
                result = op == "+" ? result + next : result - next
            }
            return result
        }

        mutating func term() -> Double? {
            guard var result = factor() else { return nil }
            while let op = peek(), op == "*" || op == "/" {
                position += 1
                guard let next = factor() else { return nil }
                if op == "/" {
                    guard next != 0 else { return nil }
                    result /= next
                } else {
                    result *= next
                }
            }
            return result
        }

        mutating func factor() -> Double? {
            guard let character = peek() else { return nil }
            if character == "-" {
                position += 1
                return factor().map { -$0 }
            }
            if character == "+" {
                position += 1
                return factor()
            }
            if character == "(" {
                position += 1
                guard let value = expression(), peek() == ")" else { return nil }
                position += 1
                return value
            }
            var digits = ""
            while position < characters.count, characters[position].isASCII, characters[position].isNumber || characters[position] == "." {
                let next = characters[position]
                digits.append(next)
                position += 1
            }
            return Double(digits)
        }

        mutating func peek() -> Character? {
            skipSpaces()
            return position < characters.count ? characters[position] : nil
        }
    }
}

#endif
