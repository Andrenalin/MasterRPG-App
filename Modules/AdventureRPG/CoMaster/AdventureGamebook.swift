// @copyright André Trettin

import CoreRPG
import Foundation

/// Makes a gamebook out of the entries of an imported Adventure: a book whose sections carry numbers and end in "turn to 112".
/// Every such sentence becomes a choice (`→ [If you open the door](link to section 112)`), so the Adventure is a decision tree
/// the Co-Master game can play (see `CoMasterTree`). The text of a section keeps its other sentences; a section without a
/// choice is an ending. Pure.
enum AdventureGamebook {
    /// A book needs at least this many numbered sections, and in half of them a way on.
    static let fewestSections = 10

    /// The entries with the references turned into choices; `nil` when the entries are no gamebook. Ids and names stay.
    static func converted(_ entries: [AdventureEntryModel], adventureId: UUID) -> [AdventureEntryModel]? {
        var sectionIds: [Int: UUID] = [:]
        for entry in entries {
            if let number = sectionNumber(of: entry.name), sectionIds[number] == nil { sectionIds[number] = entry.id }
        }
        guard sectionIds.count >= fewestSections else { return nil }

        var result = entries
        var withChoices = 0
        for (index, entry) in entries.enumerated() where sectionNumber(of: entry.name) != nil {
            let (text, references) = split(entry.content, knownNumbers: Set(sectionIds.keys))
            guard !references.isEmpty else { continue }
            withChoices += 1
            var lines = [text].filter { !$0.isEmpty }
            lines.append(contentsOf: references.compactMap { reference -> String? in
                guard let target = sectionIds[reference.number] else { return nil }
                let label = reference.label.isEmpty ? String(localized: "Go to \(String(reference.number))", bundle: .module) : reference.label
                return "\(CoMasterTree.goMarker) " + LinkBuilder.markdown(name: label, module: .adventure, itemId: adventureId, entryId: target)
            })
            result[index].content = lines.joined(separator: "\n\n")
        }
        guard withChoices * 2 >= sectionIds.count else { return nil }

        // A start that is no section (the introduction) leads to the first one.
        if let first = result.first, sectionNumber(of: first.name) == nil, !first.content.contains(CoMasterTree.goMarker),
           let firstNumber = sectionIds.keys.min(), let target = sectionIds[firstNumber] {
            let link = LinkBuilder.markdown(
                name: String(localized: "Begin the adventure", bundle: .module), module: .adventure, itemId: adventureId, entryId: target
            )
            result[0].content = [first.content, "\(CoMasterTree.goMarker) \(link)"].filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        return result
    }

    /// "12", "Section 12", "Abschnitt 12", "§12", "12.". Any other word before the number makes it no section: the name of
    /// an untitled page ("Page 1", "Seite 3") or a "Level 1" is not one. See CODE_AUDIT_32 §5.9.
    static func sectionNumber(of name: String) -> Int? {
        let pattern = #/(?:(?:section|paragraph|abschnitt|absatz|nr\.?|nummer|§)\s*)?(\d{1,4})\.?/#.ignoresCase()
        return name.trimmingCharacters(in: .whitespaces).wholeMatch(of: pattern).flatMap { Int($0.output.1) }
    }

    /// A verb that sends the reader on, or an arrow, and the number; "see" and "siehe" only with "section" or an arrow, since
    /// "see 2 guards" is a sentence of the story. The number ends the reference: a word after it has to be one that joins or
    /// continues ("turn to 5 if you win"), so that "you return to 3 old friends" and "see 3d6" are none. See
    /// CODE_AUDIT_32 §5.8.
    private static var reference: Regex<(Substring, Substring)> {
        #/(?:(?:\b(?:turn to|go to|goto|continue (?:at|with|to)|proceed to|read on at|gehe (?:weiter )?(?:zu|nach)|weiter (?:bei|mit|zu|auf)|lies weiter (?:bei|auf)|blättere (?:weiter )?(?:zu|auf))|→|->)\s*(?:(?:section|paragraph|abschnitt|absatz|nr\.?|nummer|§)\s*)?|\b(?:siehe|see)\s+(?:(?:section|paragraph|abschnitt|absatz|nr\.?|nummer)\s+|§\s*|→\s*))(\d{1,4})(?![\p{L}\d])(?!\s+(?!(?:if|or|and|otherwise|instead|to|now|then|immediately|wenn|oder|und|sonst|falls|um|dann|andernfalls|ansonsten|sofort)\b)\p{L})/#.ignoresCase()
    }

    /// The text without the sentences that send the reader on, and those as (label, section number). A sentence that names a
    /// section the book does not have stays text.
    static func split(_ content: String, knownNumbers: Set<Int>) -> (text: String, references: [(label: String, number: Int)]) {
        var references: [(label: String, number: Int)] = []
        var lines: [String] = []
        for line in content.components(separatedBy: "\n") {
            var kept: [String] = []
            for sentence in sentences(of: line) {
                let found = choices(in: sentence)
                if !found.isEmpty, found.allSatisfy({ knownNumbers.contains($0.number) }) {
                    references.append(contentsOf: found)
                } else {
                    kept.append(sentence)
                }
            }
            lines.append(kept.joined(separator: " "))
        }
        let text = lines.joined(separator: "\n").replacing(#/\n{3,}/#, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, references)
    }

    /// One choice for every reference of a sentence ("If you win, turn to 12, otherwise turn to 40."): each is labelled with
    /// the words before it, the last one with the words after it too.
    private static func choices(in sentence: String) -> [(label: String, number: Int)] {
        let matches = sentence.matches(of: reference)
        var result: [(label: String, number: Int)] = []
        var start = sentence.startIndex
        for (index, match) in matches.enumerated() {
            guard let number = Int(match.output.1) else { continue }
            var label = String(sentence[start..<match.range.lowerBound])
            if index == matches.count - 1 { label += sentence[match.range.upperBound...] }
            label = label.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:.-–—()[]\"“”"))
            result.append((AdventureAnswerLabel.capitalized(label), number))
            start = match.range.upperBound
        }
        return result
    }

    /// The sentences of a line, split after . ! ? and ; that are followed by a space (a leading number such as "3." stays whole).
    private static func sentences(of line: String) -> [String] {
        var result: [String] = []
        var current = ""
        let characters = Array(line)
        for (index, character) in characters.enumerated() {
            current.append(character)
            guard ".!?;".contains(character) else { continue }
            let next = index + 1 < characters.count ? characters[index + 1] : " "
            // "3." at the start of a sentence is a number, not the end of one.
            let isNumbering = character == "." && current.trimmingCharacters(in: .whitespaces).dropLast().allSatisfy(\.isNumber)
            if next.isWhitespace, !isNumbering {
                result.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { result.append(rest) }
        return result.filter { !$0.isEmpty }
    }
}

private enum AdventureAnswerLabel {
    static func capitalized(_ text: String) -> String {
        text.prefix(1).localizedUppercase + text.dropFirst()
    }
}
