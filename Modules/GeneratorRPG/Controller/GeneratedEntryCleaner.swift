// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Turns the entries the extraction model wrote into entries a game master is glad to get: titles
/// without list numbers or markdown, short enough to scan, content without the model talking to
/// the game master, no empty entries or repeats of what the sheet already has, and a list short
/// enough to review.
///
/// Nothing the model wrote is dropped without a reason: text cut from a title moves to the
/// content, a repeated title and follow-up ideas ("hooks") are merged into the entry they belong
/// to, and entries beyond the list limit are merged into the last one as far as it fits.
///
/// Pure and prefix-stable: the first n results of a list only depend on the first n inputs
/// (titles and order never change when the list grows, only the content of an entry can grow), so
/// the entries cleaned while the extraction still streams are the beginning of the final list and
/// `SheetRootModel.mergeAIGenerated(_:)`, which merges by position, keeps its drafts.
struct GeneratedEntryCleaner: Sendable {
    struct Entry: Sendable, Equatable {
        var title: String
        var content: String
    }

    /// Titles longer than this are cut (see `shortenedTitle`).
    var maximumTitleWords = 8
    var maximumTitleCharacters = 80
    /// A title cut without a separator keeps this many words.
    var fallbackTitleWords = 6
    /// Content is not merged beyond this length.
    var maximumContentCharacters = 1_400
    /// A reply is a few ideas to pick from, not a chapter. More entries are merged into the last
    /// one, unless the game master asked for more.
    var maximumEntries = 3

    /// Openings that address the game master instead of being content.
    static let chatOpenings = [
        "as an ai", "as a language model", "i cannot", "i can't", "i'm sorry", "i am sorry", "sure,", "sure!",
        "certainly", "of course", "here are", "here is", "here's", "ich kann nicht", "es tut mir leid",
        "als ki", "hier sind", "hier ist", "natürlich", "gerne"
    ]

    /// Words of titles that label follow-up ideas ("Hooks", "Possible threads") the generation
    /// instructions ask for: those belong to the entry before them, they are not entries.
    static let sideWords: Set<String> = [
        "hook", "hooks", "thread", "threads", "outcome", "outcomes", "follow", "followup", "followups",
        "handlungsstrang", "handlungsstrange", "handlungsfaden", "drawback", "drawbacks", "nachteil", "nachteile"
    ]

    /// Cleans `raw` in order. `existingTitles` are the titles the sheet already has; `requestedCount`
    /// is the number of entries the game master asked for, if they named one.
    func cleaned(_ raw: [Entry], existingTitles: [String] = [], requestedCount: Int? = nil) -> [Entry] {
        let limit = max(maximumEntries, requestedCount ?? 0)
        let existing = Set(existingTitles.map(Self.key))
        var result: [Entry] = []
        for entry in raw {
            guard let entry = cleaned(entry), !existing.contains(Self.key(entry.title)) else { continue }
            if let index = result.firstIndex(where: { Self.key($0.title) == Self.key(entry.title) }) {
                merge(entry.content, into: &result[index])
            } else if let last = result.indices.last, Self.isSide(entry.title) {
                merge(Self.text(of: entry), into: &result[last])
            } else if result.count >= limit {
                merge(Self.text(of: entry), into: &result[result.count - 1])
            } else {
                result.append(entry)
            }
        }
        return result
    }

    /// One entry cleaned, or `nil` when nothing usable is left.
    func cleaned(_ entry: Entry) -> Entry? {
        var title = Self.plainTitle(entry.title)
        var content = Self.withoutChatOpening(Self.withoutStrayBraces(entry.content))
        if exceedsTitleLimits(title) {
            let (short, rest) = shortenedTitle(title)
            title = short
            if !rest.isEmpty, !content.localizedStandardContains(rest) {
                content = content.isEmpty ? rest : rest + "\n" + content
            }
        }
        guard !title.isEmpty, !content.isEmpty else { return nil }
        return Entry(title: title, content: content)
    }

    // MARK: - Merging

    /// Adds `text` to the content of `entry` when it is not in there yet and the content stays
    /// within the limit.
    private func merge(_ text: String, into entry: inout Entry) {
        guard !text.isEmpty, !entry.content.localizedStandardContains(text) else { return }
        let merged = entry.content + "\n" + text
        guard merged.count <= maximumContentCharacters else { return }
        entry.content = merged
    }

    /// The entry as text for the content of another one.
    private static func text(of entry: Entry) -> String {
        let title = entry.title
        guard !entry.content.localizedStandardContains(title) else { return entry.content }
        return "\(title): \(entry.content)"
    }

    static func isSide(_ title: String) -> Bool {
        key(title).split(separator: " ").contains { sideWords.contains(String($0)) }
    }

    // MARK: - Titles

    /// The title without list number, markdown, wrapping quotes and trailing colon or period.
    static func plainTitle(_ title: String) -> String {
        var text = title.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while let match = text.prefixMatch(of: #/([-*•#>]+|\d+\s*[.):-])\s*/#) {
            text = String(text[match.range.upperBound...])
        }
        let edge = CharacterSet(charactersIn: ":.;,-–—*#\"'“”„‘’«» ").union(.whitespacesAndNewlines)
        return text.trimmingCharacters(in: edge)
    }

    func exceedsTitleLimits(_ title: String) -> Bool {
        title.split(whereSeparator: \.isWhitespace).count > maximumTitleWords || title.count > maximumTitleCharacters
    }

    /// A short title for a sentence-like one and the rest of the sentence. The title ends at the
    /// first colon, dash, semicolon, bracket or sentence end that leaves a short title; without
    /// such a separator it is the first words.
    func shortenedTitle(_ title: String) -> (title: String, rest: String) {
        for separator in [": ", " – ", " — ", " - ", "; ", " (", ", ", ". "] {
            guard let range = title.range(of: separator) else { continue }
            let head = Self.plainTitle(String(title[..<range.lowerBound]))
            guard !head.isEmpty, !exceedsTitleLimits(head) else { continue }
            let rest = String(title[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let restStart = separator == " (" ? "(" + rest : rest
            return (head, Self.capitalizingFirstLetter(restStart))
        }
        let words = title.split(whereSeparator: \.isWhitespace)
        let head = Self.plainTitle(words.prefix(fallbackTitleWords).joined(separator: " "))
        return (head, title)
    }

    // MARK: - Content

    /// The content without an opening sentence that talks to the game master ("Sure, here are
    /// …:"). Text after the colon or the sentence end stays.
    static func withoutChatOpening(_ content: String) -> String {
        var text = content
        while isChat(text) {
            let line = text.prefix { !$0.isNewline }
            let head = line.prefix(160)
            if let end = head.firstIndex(where: { ":!?.".contains($0) }) {
                text = String(text[text.index(after: end)...])
            } else if let newline = text.firstIndex(where: \.isNewline) {
                text = String(text[newline...])
            } else {
                return content
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    /// The text without the braces and commas of the data format the model sometimes leaves at
    /// the end of a text ("… the guardian.}, {").
    static func withoutStrayBraces(_ text: String) -> String {
        let stray = CharacterSet(charactersIn: "{},").union(.whitespacesAndNewlines)
        return text.trimmingCharacters(in: stray)
    }

    static func isChat(_ text: String) -> Bool {
        let opening = normalized(text)
        return chatOpenings.map(normalized).contains { phrase in
            guard opening.hasPrefix(phrase) else { return false }
            // "natürlich" opens a chat reply, "natürliche Höhlen" does not.
            guard let next = opening.dropFirst(phrase.count).first, phrase.last?.isLetter == true else { return true }
            return !next.isLetter
        }
    }

    // MARK: - Request

    private static let countWords: [String: Int] = [
        "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "zwei": 2, "drei": 3, "vier": 4, "funf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10
    ]

    /// The number of things the game master asked for ("three NPCs", "gimme 3 rumors"), if the
    /// request names one. Only the text before the material block counts: a refined entry's own
    /// text is no request.
    static func requestedCount(in request: String, materialStart: String) -> Int? {
        let text = request.components(separatedBy: materialStart).first ?? request
        let numbers = normalized(text).split { !$0.isLetter && !$0.isNumber }.compactMap { word -> Int? in
            countWords[String(word)] ?? Int(word).flatMap { (2...12).contains($0) ? $0 : nil }
        }
        return numbers.first
    }

    // MARK: - Helpers

    static func key(_ text: String) -> String {
        normalized(text).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func capitalizingFirstLetter(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}

#endif
