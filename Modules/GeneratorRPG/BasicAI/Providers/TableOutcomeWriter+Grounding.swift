// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// The rules in code that decide what of a generated outcome the roll backs: groups, values, the thing and the name.
extension TableOutcomeWriter {
    // MARK: - Group grounding

    /// The word for a count group, by the English name of the table's language; English for any
    /// other. A group the model names so is dropped; `grounded` writes the count without a name.
    static let countWords: [String: String] = [
        "German": "Anzahl", "English": "Count", "French": "Nombre", "Spanish": "Cantidad",
        "Italian": "Quantità", "Dutch": "Aantal", "Portuguese": "Quantidade", "Polish": "Liczba"
    ]

    /// `outcome` with only the groups the roll backs up, every detail kept, and the count first
    /// when one is due:
    /// - A group with a number the material does not have is dropped (measured: the model gave a
    ///   potion without any value "Heilung: +2"), and so is one that only repeats the rolled thing
    ///   ("Rarität: einzigartig" for "Einzigartig").
    /// - A thing that is used up gets a count group: the die written before it in a detail
    ///   ("d20 Bogenpfeile"), else "1". Measured: asked for as a group, the model never wrote it.
    /// - A value of a detail line no group has is added to the group of its line (`completed`).
    /// - With no group left, the count "1" is the content: the user's rule "Allheilungstrank" / "1".
    static func grounded(
        _ outcome: TableReadableOutcome,
        usage: TableOutcomeUsage,
        lines: [String],
        rolledThings: [String],
        material: String,
        language: String?
    ) -> TableReadableOutcome {
        typealias Group = TableReadableOutcome.Group
        let materialNumbers = Set(numbers(in: material))
        let countWord = language.flatMap { countWords[$0] } ?? "Count"
        let materialWords = words(material)
        let nameWords = words(outcome.name)
        var groups = outcome.groups.filter { group in
            let contentWords = words(group.content)
            // "Item: Elfenstiefel" for the name "Magische Elfenstiefel" says nothing more.
            let repeatsName = !contentWords.isEmpty && numbers(in: group.content).isEmpty
                && contentWords.allSatisfy { word in nameWords.contains { isForm(word, of: $0, compounds: false) } }
            guard !repeatsName else { return false }
            let repeatsRolledThing = !contentWords.isEmpty && numbers(in: group.content).isEmpty
                && contentWords.allSatisfy { isGrounded(name: $0, in: rolledThings) }
            // Nothing of it in the roll: "Rarity: unique" for a list entry "Einzigartig".
            let longWords = contentWords.filter { $0.count >= 4 }
            let isBackedText = !numbers(in: group.content).isEmpty || longWords.isEmpty
                || longWords.contains { isBacked($0, by: materialWords) }
            return numbers(in: group.text).allSatisfy(materialNumbers.contains) && !repeatsRolledThing && isBackedText
                && group.name.caseInsensitiveCompare(countWord) != .orderedSame
        }
        groups = groups.map { tidied($0, lines: lines) }
        let elements = lines.flatMap { $0.components(separatedBy: chainSeparator) }
        if let written = writtenCount(of: usage.thing.isEmpty ? outcome.name : usage.thing, in: elements) {
            // "d20 Bogenpfeile": a count written before the thing counts whatever the thing is.
            groups.insert(Group(name: countWord, content: written), at: 0)
        } else if usage.isUsedUp {
            groups.insert(Group(name: countWord, content: "1"), at: 0)
        }
        groups = merged(completed(groups, lines: lines, thing: usage.thing))
        if groups.isEmpty {
            groups = [Group(name: countWord, content: "1")]
        }
        // The count says itself: "1", "d20", not "Anzahl: 1" (user decision). Named until here so
        // `merged` keeps it apart from the other unnamed groups.
        groups = groups.map { $0.name == countWord ? Group(name: "", content: $0.content) : $0 }
        return TableReadableOutcome(name: outcome.name, groups: Array(groups.prefix(maximumGroups)))
    }

    /// `groups` with one group per name, in the order of first use, each value said once.
    /// Measured: renaming by detail line gave two groups "Zaubereffekt", and a completed value
    /// repeated one the model had written ("Wechsel Zauber, Wechsel Zauber").
    static func merged(_ groups: [TableReadableOutcome.Group]) -> [TableReadableOutcome.Group] {
        var names: [String] = []
        var values: [String: [String]] = [:]
        for group in groups {
            let key = group.name.lowercased()
            if values[key] == nil {
                names.append(group.name)
                values[key] = []
            }
            for value in valueParts(group.content)
            where !(values[key] ?? []).contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) {
                values[key, default: []].append(value)
            }
        }
        return names.map { name in
            TableReadableOutcome.Group(name: name, content: (values[name.lowercased()] ?? []).joined(separator: ", "))
        }
    }

    /// The die or number written right before `thing` in a detail ("d20" in "d20 Bogenpfeile,
    /// nach 1. Treffer …", "3" in "3 Heiltränke"), or `nil`.
    static func writtenCount(of thing: String, in elements: [String]) -> String? {
        let thingWords = words(thing).filter { $0.count >= 4 }
        guard !thingWords.isEmpty else { return nil }
        for element in elements {
            for part in valueParts(element) {
                guard let match = part.prefixMatch(of: #/(\d*[dDwW]\d+|\d+)\s+(\p{L}+)/#) else { continue }
                let word = words(String(match.output.2)).first ?? ""
                if thingWords.contains(where: { isForm(word, of: $0, compounds: false) || $0.hasSuffix(word) || word.hasSuffix($0) }) {
                    return String(match.output.1)
                }
            }
        }
        return nil
    }

    /// `group` with a repeated value said once ("seltene, Zauber, seltene" → "seltene, Zauber"),
    /// and named by the first result of its detail line when its name is only a part of that word
    /// ("Aktion" for "Freiaktion › Waffe ziehen"; measured in every run of that roll).
    static func tidied(_ group: TableReadableOutcome.Group, lines: [String]) -> TableReadableOutcome.Group {
        var seen = Set<String>()
        let content = valueParts(group.content)
            .filter { seen.insert($0.lowercased()).inserted }
            .joined(separator: ", ")
        var name = group.name
        let nameWords = words(name)
        if nameWords.count == 1, let nameWord = nameWords.first, nameWord.count >= 3 {
            let contentWords = words(content).filter { $0.count >= 4 }
            for line in lines {
                let elements = line.components(separatedBy: chainSeparator)
                guard elements.count >= 2, let first = elements.first else { continue }
                let firstWords = words(first)
                guard firstWords.count == 1, let firstWord = firstWords.first, firstWord != nameWord,
                      firstWord.hasSuffix(nameWord) || firstWord.hasPrefix(nameWord) else { continue }
                let lineWords = elements.dropFirst().flatMap(words)
                if contentWords.contains(where: { word in lineWords.contains { isForm(word, of: $0, compounds: false) } }) {
                    name = clean(first)
                    break
                }
            }
        }
        return TableReadableOutcome.Group(name: name, content: content)
    }

    /// `groups` with every value of the detail lines: a value (the last result of a line, split
    /// at commas outside brackets) is missing when a number of it is in no group, or none of its
    /// longer words is. It is added to the group sharing the most words with the rest of its line,
    /// or as a group of its own named by the line's first result. Words of `thing` count as
    /// present: the name holds them. Measured: the model dropped the spell of a cloak with
    /// embedded spell charges ("Schatten") and the spell group of a bonus ("Schattenzauber").
    static func completed(_ groups: [TableReadableOutcome.Group], lines: [String], thing: String) -> [TableReadableOutcome.Group] {
        var groups = groups
        let thingWords = words(thing)
        for line in lines {
            let elements = line.components(separatedBy: chainSeparator)
            guard let last = elements.last else { continue }
            for value in valueParts(last) {
                let text = groups.map(\.text).joined(separator: " ")
                let textWords = words(text)
                // "Schild" and "Metall-" are in "Metallschild", "Kurz-" in "Kurzschwert".
                let valueWords = words(value).filter { word in
                    word.count >= 4 && !thingWords.contains {
                        isForm(word, of: $0, compounds: false) || $0.contains(word) || word.contains($0)
                    }
                }
                let hasNumbers = numbers(in: value).allSatisfy(Set(numbers(in: text)).contains)
                // More than half of its words: "Zauber wechseln" is not there with only "Zauber".
                let present = valueWords.filter { word in textWords.contains { isForm(word, of: $0, compounds: false) } }
                let hasWords = valueWords.isEmpty || present.count * 2 > valueWords.count
                guard !(hasNumbers && hasWords) else { continue }

                let context = elements.dropLast().flatMap(words)
                let shared = groups.map { group in
                    words(group.text).filter { word in context.contains { isForm(word, of: $0, compounds: false) } }.count
                }
                if let best = shared.indices.max(by: { shared[$0] < shared[$1] }), shared[best] > 0 {
                    let group = groups[best]
                    groups[best] = TableReadableOutcome.Group(name: group.name, content: "\(group.content), \(value)")
                } else {
                    let name = elements.count > 1 ? clean(elements[0]) : ""
                    groups.append(TableReadableOutcome.Group(name: name, content: value))
                }
            }
        }
        return groups
    }

    /// `text` split at commas that are not inside brackets: "Gift (PW: 20, keine Abwehr)!" stays one.
    static func valueParts(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        for character in text {
            switch character {
            case "(", "[": depth += 1
            case ")", "]": depth = max(0, depth - 1)
            default: break
            }
            if character == ",", depth == 0 {
                parts.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(current)
        return parts.map(clean).filter { !$0.isEmpty }
    }

    /// The generation's `thing` when the roll backs it: every longer word of it is a form of a
    /// word of the details, or a compound of two of them ("Kurzschwert" from "Schwert, Kurz-"; not
    /// "Langschwert"). `nil` when it is empty, invented, or only the rolled thing again (it says no
    /// more than "Waffe").
    static func groundedThing(_ thing: String, in details: [String], rolledThings: [String]) -> String? {
        let thing = clean(thing)
        let thingWords = words(thing).filter { $0.count >= 4 }
        guard !thingWords.isEmpty, thing.split(whereSeparator: \.isWhitespace).count <= maximumNameWords else { return nil }
        let rolledWords = rolledThings.flatMap(words)
        let sourceWords = details.flatMap(words) + rolledWords
        guard thingWords.allSatisfy({ isBacked($0, by: sourceWords) }) else { return nil }
        guard !thingWords.allSatisfy({ word in rolledWords.contains { isForm(word, of: $0, compounds: false) } }) else {
            return nil
        }
        return thing
    }

    /// Whether `word` is a form of one of `sourceWords`, or a compound of two of them: a head it
    /// ends with and a modifier another starts with ("kurzschwert" from "schwert" and "kurz").
    /// "doppelbonus" is no compound of "bonus": nothing in the roll says "doppel".
    static func isBacked(_ word: String, by sourceWords: [String]) -> Bool {
        if sourceWords.contains(where: { isForm(word, of: $0, compounds: false) }) { return true }
        return sourceWords.contains { head in
            guard head.count >= 4, word.count > head.count + 2, word.hasSuffix(head) else { return false }
            let modifier = String(word.dropLast(head.count))
            return sourceWords.contains { $0.hasPrefix(modifier) || isForm(modifier, of: $0, compounds: false) }
        }
    }

    /// What may back a name: the rolled things, and of the first detail line (from the table the
    /// entry rolls first) its first result, or a later result when an earlier part of the line is
    /// the rolled thing's kind ("Nahkampfwaffe › Flegel" for "Waffe"). Table titles never back a
    /// name. Measured: "Schleichen" (a skill bonus), "Heldenglück" (a talent) and "Zauber Licht"
    /// (a scroll's spell under the title "Zauber, gebräuchlich") named magic things.
    static func nameSources(lines: [String], titles: Set<String>, rolledThings: [String]) -> [String] {
        guard let first = lines.first else { return rolledThings }
        let elements = first.components(separatedBy: chainSeparator)
        let rolledWords = rolledThings.flatMap(words).filter { $0.count >= 4 }
        var sources = rolledThings
        for (index, element) in elements.enumerated() where !titles.contains(element) {
            // A title counts here: "Nahkampfwaffeart" (a kind of "Waffe") comes before the results.
            let earlier = elements.prefix(index).flatMap(words)
            let isOfRolledKind = earlier.contains { word in
                rolledWords.contains { isForm(word, of: $0, compounds: true) || word.contains($0) }
            }
            if index == 0 || isOfRolledKind {
                sources.append(element)
            }
        }
        return sources
    }

    /// The titles `detailLines` adds for tables rolled by an empty entry ("Zauber, gebräuchlich").
    static func rolledTitles(_ nodes: [TableOutcomeNode]) -> Set<String> {
        var titles = Set<String>()
        func walk(_ node: TableOutcomeNode) {
            if clean(node.result).isEmpty {
                node.children.forEach { titles.insert(strippedTitle($0.title)) }
            }
            node.children.forEach(walk)
        }
        nodes.forEach(walk)
        return titles
    }

    /// Words that say nothing about what a name names.
    static let functionWords: Set<String> = [
        "mit", "der", "die", "das", "des", "den", "dem", "und", "von", "ein", "eine", "the", "and", "with", "of", "a"
    ]

    /// Whether a word of `name` other than a function word is backed by `sources` (`isBacked`).
    static func isNameBacked(_ name: String, by sources: [String]) -> Bool {
        let sourceWords = sources.flatMap(words)
        return words(name).contains { !functionWords.contains($0) && isBacked($0, by: sourceWords) }
    }

    /// Whether `name` holds every longer word of `thing`, or a form of it.
    static func names(_ thing: String, in name: String) -> Bool {
        let nameWords = words(name)
        return words(thing).filter { $0.count >= 4 }.allSatisfy { word in
            nameWords.contains { isForm($0, of: word, compounds: true) || isForm(word, of: $0, compounds: false) }
        }
    }

    /// The digit runs of `text`: "+2" and "PW 20" give "2" and "20"; "d20" gives "20".
    static func numbers(in text: String) -> [String] {
        text.matches(of: #/\d+/#).map { String($0.output) }
    }

    // MARK: - Name grounding

    /// The results of the top table, which the name is about ("Rüstungen"); a top result left
    /// empty counts by its table title.
    static func rolledThings(_ nodes: [TableOutcomeNode]) -> [String] {
        nodes
            .map { clean($0.result).isEmpty ? strippedTitle($0.title) : clean($0.result) }
            .filter { !$0.isEmpty }
    }

    /// Whether a word of `name` is a word of one of `sources` or a form of it: the same start
    /// for the length of the shorter word (at least three letters) and at most three letters
    /// longer or shorter ("Rüstung" / "Rüstungen", "Gegenstand" / "Gegenstände"). A compound
    /// that only starts with a source word ("Talentschatz" / "Talent") is no form of it.
    /// Measured: the model named "Gegenstände" with talent details "Magischer Schatz",
    /// "Magischer Effekt" or "Magischer Talentschatz" in every run.
    /// With `compounds`, a compound ending in a source word also counts ("Kurzschwert" /
    /// "Schwert"): German puts the head noun last, so "Talentschatz" is still no form of "Talent".
    static func isGrounded(name: String, in sources: [String], compounds: Bool = false) -> Bool {
        let sourceWords = sources.flatMap(words)
        return words(name).contains { word in
            sourceWords.contains { isForm(word, of: $0, compounds: compounds) }
        }
    }

    /// Whether `word` is `source` or a form of it (see `isGrounded`); both folded already.
    static func isForm(_ word: String, of source: String, compounds: Bool) -> Bool {
        TableOutcomeSimplifier.isForm(word, of: source, compounds: compounds)
    }

    static func words(_ text: String) -> [String] {
        TableOutcomeSimplifier.words(text)
    }
}

#endif
