// @copyright André Trettin

import Foundation

/// A creature or person of an adventure whose stat block the text reader found, read into the entries of a Character.
public struct AdventureCharacter: Sendable, Equatable {
    public init(segmentIndex: Int, name: String?, sectionIndex: Int, page: Int, result: CharacterImportResult, description: String) {
        self.segmentIndex = segmentIndex
        self.name = name
        self.sectionIndex = sectionIndex
        self.page = page
        self.result = result
        self.description = description
    }

    /// The index of the stat block in `AdventureClassification.segments`; a picture's use `.character(segment:)` names it.
    public var segmentIndex: Int
    /// The creature's name (the title of its section); `nil` when nothing names it.
    public var name: String?
    /// The section the entry of the Adventure that links to the Character is.
    public var sectionIndex: Int
    /// The first page of the stat block.
    public var page: Int
    /// The values and abilities of the stat block, as the Character's entries.
    public var result: CharacterImportResult
    /// What the stat block says that no label took (a sentence of the description); it becomes the Character's description.
    public var description: String
}

/// Reads the stat blocks the text reader labelled as `character` into Characters: the short version of "New Character from
/// PDF", for the small stat blocks of monsters and persons of an adventure.
///
/// A stat block is a run of labels and values ("KÖR: 8 AGI: 7", "Talente: Parade I, Einstecker I", "Beute: BW: 1A:5 GH: 6").
/// Each label starts an entry, its value is the text up to the next label; a whole number is a number entry, anything else
/// text. A line that starts with a name and a colon after the numbers ("Dunkelsicht: Kann selbst …") is an ability and
/// an entry of its own. A label that a block names twice (two creatures cut into one block by the columns) keeps its first
/// value; the later values go to the description, so nothing of the text is lost.
public enum AdventureStatBlockReader {
    /// The Characters of the stat blocks in `text`, in the order of the text.
    public static func characters(in text: AdventureText, classification: AdventureClassification) -> [AdventureCharacter] {
        classification.segments.enumerated().compactMap { index, segment -> AdventureCharacter? in
            guard segment.kind == .character, let parsed = parse(segment.text) else { return nil }
            let range = segment.sectionRange
            // The creature is named by its section: the last titled one of the range that has the name.
            let named = range.last { text.sections.indices.contains($0) && text.sections[$0].title.trimmingCharacters(in: .whitespaces) == segment.name }
            let sectionIndex = min(named ?? range.lowerBound, max(0, text.sections.count - 1))
            let page = text.sections.indices.contains(range.lowerBound) ? text.sections[range.lowerBound].firstPage : 1
            return AdventureCharacter(
                segmentIndex: index,
                name: segment.name.flatMap(creatureName(from:)),
                sectionIndex: sectionIndex,
                page: page,
                result: parsed.result,
                description: parsed.description
            )
        }
    }

    /// The name of a creature from the title of its section. A title of a book often has more than the name: the chapter
    /// ("Bestiarium D – Kriegsdämon", "Elementare – Bestiarium E – Erdelementar I"), the values read as a heading ("88 14 4 3 –
    /// Adler", "KÖR: 6 AGI: 8 GEI: 0 – Skelett"). The name is the last part after a dash that is none of these; a title that is
    /// only values or a letter or two is no name.
    static func creatureName(from title: String) -> String? {
        let parts = title.components(separatedBy: " – ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let names = parts.filter { part in
            let folded = AdventureStatBlockRules.fold(part)
            return part.contains(where: \.isLetter) && !folded.hasPrefix("bestiarium") && AdventureStatBlockRules.labels(in: part).isEmpty
        }
        guard let last = names.last, last.filter(\.isLetter).count >= minimumNameLetters else { return nil }
        return TablePdfNaming.creatureName(last)
    }

    /// A name has at least this many letters ("EN" is no name).
    private static let minimumNameLetters = 3

    /// The entries and the description of one stat block; `nil` when it has no value to make an entry of.
    /// The creature of `text`, a stat block the user says an entry of the Adventure is (the review): named `name`, on `page`;
    /// `nil` when the text is no stat block.
    public static func character(from text: String, name: String?, page: Int) -> AdventureCharacter? {
        guard let parsed = parse(text) else { return nil }
        return AdventureCharacter(segmentIndex: 0, name: name, sectionIndex: 0, page: page, result: parsed.result, description: parsed.description)
    }

    static func parse(_ text: String) -> (result: CharacterImportResult, description: String)? {
        var entries: [CharacterImportResult.Entry] = []
        var taken = Set<String>()
        var rest: [String] = []
        // The label the tokens go to, and the words of its value.
        var open: (name: String, isBare: Bool, isShort: Bool, words: [String])?

        func close() {
            guard let label = open else { return }
            open = nil
            let value = label.words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,;"))
            let key = AdventureStatBlockRules.fold(label.name)
            if value.isEmpty { return }
            guard taken.insert(key).inserted else {
                // The second creature of a block that the columns cut together.
                rest.append("\(label.name): \(value)")
                return
            }
            entries.append(CharacterSheetEntries.entry(name: label.name, value: value))
        }

        for paragraph in text.components(separatedBy: "\n\n") {
            let tokens = paragraph.split(whereSeparator: \.isWhitespace)
            guard !tokens.isEmpty else { continue }
            let startsWithLabel = AdventureStatBlockRules.label(of: tokens[0]) != nil
            // An ability after the numbers: "Dunkelsicht: Kann selbst im Dunkeln sehen."
            let awaitsValue = open.map { $0.words.isEmpty } ?? false
            if !startsWithLabel, !entries.isEmpty, !awaitsValue, let ability = ability(in: paragraph), taken.insert(AdventureStatBlockRules.fold(ability.name)).inserted {
                close()
                entries.append(CharacterSheetEntries.entry(name: ability.name, value: ability.value))
                continue
            }
            for token in tokens {
                if AdventureStatBlockRules.label(of: token) != nil {
                    let printed = String(token.prefix { $0 != ":" }).trimmingCharacters(in: CharacterSet(charactersIn: "•·-–()*"))
                    let tail = token.drop { $0 != ":" }.dropFirst()
                    let isBare = !token.contains(":")
                    if var previous = open, previous.isBare, isBare, previous.words.isEmpty {
                        // "Bewaffnung Panzerung": the headings of two columns over one list of items.
                        if !previous.name.localizedStandardContains(printed) { previous.name += " / " + printed }
                        open = previous
                        continue
                    }
                    close()
                    let isShort = AdventureStatBlockRules.abbreviations.contains(AdventureStatBlockRules.fold(printed))
                    open = (printed, isBare, isShort, tail.isEmpty ? [] : [String(tail)])
                } else if let label = open, !(label.isShort && !label.words.isEmpty) {
                    open?.words.append(String(token))
                } else {
                    rest.append(String(token))
                }
            }
        }
        close()
        // A creature has numbers ("KÖR: 8"); labels with no number are the headings of a blank sheet or form.
        guard entries.filter({ $0.kind == .number || $0.kind == .decimal }).count >= minimumNumberValues else { return nil }
        let result = CharacterImportResult(sections: [CharacterImportResult.Section(id: UUID(), title: "", entries: entries)], pendingDice: [])
        return (result, joined(rest))
    }

    /// "Dunkelsicht: Kann selbst im Dunkeln sehen." as a name and a text; `nil` when the paragraph is no ability: the name is a
    /// few words with all its brackets closed ("Segen (PW" is the start of a list of spells).
    private static func ability(in paragraph: String) -> (name: String, value: String)? {
        guard AdventureStatBlockRules.isAbility(paragraph), let colon = paragraph.firstIndex(of: ":") else { return nil }
        let name = paragraph[..<colon].trimmingCharacters(in: .whitespaces)
        let value = paragraph[paragraph.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !value.isEmpty, name.split(separator: " ").count <= maximumAbilityNameWords,
              name.filter({ $0 == "(" }).count == name.filter({ $0 == ")" }).count else { return nil }
        return (name, value)
    }

    /// A stat block has at least this many values that are numbers.
    static let minimumNumberValues = 2

    /// The name of an ability has at most this many words.
    private static let maximumAbilityNameWords = 5

    /// The words and lines that no entry took, as text.
    private static func joined(_ pieces: [String]) -> String {
        pieces.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

extension TablePdfNaming {
    /// The name of a creature as its section is titled: small capitals ("KriegEr dEr Karta") are written as a name.
    static func creatureName(_ title: String) -> String {
        cased(title, mixedInnerCapitals: 1)
    }
}
