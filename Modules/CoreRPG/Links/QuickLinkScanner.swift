// @copyright André Trettin

import Foundation

/// The quick linker: replaces the occurrences of a table's entry names in a text by links to
/// that table entry.
///
/// Matching is case-insensitive and whole-word, and a link keeps the casing of the text it
/// replaces ("wolf" stays "wolf"). The longest name wins where two names overlap (`Dire Wolf`
/// before `Wolf`), and text that already sits inside a markdown link is left alone.
public enum QuickLinkScanner {
    /// Names shorter than this are not linked: "A", "I" or "Ox" turned up all over prose.
    /// See CODE_AUDIT_Since_3.0.1 §5.9.
    public static let minimumNameLength = 3

    public struct Result: Equatable, Sendable {
        public let text: String
        public let count: Int
    }

    /// One link candidate per entry of `table`, skipping entries without a usable name, names
    /// shorter than `minimumNameLength`, and entries named like a dice roll range (`1`, `5-10`),
    /// so numbers never turn into links.
    @MainActor
    public static func candidates(for table: some ItemDataAccessible) -> [LinkEntryModel] {
        candidates(tableId: table.id, module: type(of: table).typeId, entries: table.entries.map { (id: $0.id, name: $0.name) })
    }

    /// A name that is only a roll range ("7", "5-10"). `TableRollRange.selectorRange` also
    /// matches a name that starts with a number, so "2 Wolves" was never linked.
    /// See CODE_AUDIT_31 §5.47.
    static func isRollRangeOnly(_ name: String) -> Bool {
        TableRollRange.selectorRange(for: name) != nil
            && name.allSatisfy { ($0.isASCII && $0.isNumber) || $0.isWhitespace || $0 == "-" || $0 == "–" || $0 == "—" }
    }

    public static func candidates(tableId: UUID, module: NetworkModules, entries: [(id: UUID, name: String)]) -> [LinkEntryModel] {
        var seen = Set<String>()
        return entries.compactMap { entry in
            let name = entry.name.withoutLink().trimmingCharacters(in: CharacterSet(charactersIn: "* ").union(.whitespacesAndNewlines))
            guard name.count >= minimumNameLength,
                  !name.contains(where: { $0 == "[" || $0 == "]" }),
                  !isRollRangeOnly(name),
                  seen.insert(name.lowercased()).inserted else { return nil }
            return LinkEntryModel(
                reference: name,
                markdownUrl: LinkBuilder.markdown(name: name, module: module, itemId: tableId, entryId: entry.id)
            )
        }
    }

    /// What a Quick Link scan of the quick editor's text did.
    public enum Outcome: Equatable, Sendable {
        case linked(Result)
        /// The chosen table is the item being edited. Its entries would link to themselves, so
        /// the scan is skipped and the editor says why.
        case sameTable
    }

    /// Links the entries of `table` in the content of `text`, unless `table` is the item being
    /// edited (`editedItemId`).
    @MainActor
    public static func scan(_ table: some ItemDataAccessible, editedItemId: UUID, text: String) -> Outcome {
        guard table.id != editedItemId else { return .sameTable }
        return .linked(applyToContent(candidates(for: table), to: text))
    }

    /// `apply(_:to:)` on the content lines of an entry text only, as `EntryTextParser` reads it.
    /// A title line that gained a link was a new name: on Apply the entry matched nothing and was
    /// created again, so a map room lost its outline and a character value its dice and formula.
    /// See CODE_AUDIT_Since_3.0.1 §5.1.
    public static func applyToContent(_ candidates: [LinkEntryModel], to text: String) -> Result {
        var count = 0
        let linked = EntryTextParser().transformingContent(of: text) { line in
            let result = apply(candidates, to: line)
            count += result.count
            return result.text
        }
        return Result(text: count > 0 ? linked : text, count: count)
    }

    public static func apply(_ candidates: [LinkEntryModel], to text: String) -> Result {
        let protectedRanges = text.ranges(of: LinkBuilder.markdownLinkPattern)
        var replacements: [(range: Range<String.Index>, markdownUrl: String)] = []

        for candidate in candidates.sorted(by: { $0.reference.count > $1.reference.count }) where !candidate.reference.isEmpty {
            var searchRange = text.startIndex..<text.endIndex
            while let range = text.range(of: candidate.reference, options: .caseInsensitive, range: searchRange) {
                searchRange = range.upperBound..<text.endIndex
                guard isWholeWord(range, of: candidate.reference, in: text),
                      !protectedRanges.contains(where: { $0.overlaps(range) }),
                      !replacements.contains(where: { $0.range.overlaps(range) }) else { continue }
                replacements.append((range: range, markdownUrl: candidate.markdownUrl))
            }
        }
        guard !replacements.isEmpty else { return Result(text: text, count: 0) }

        let linked = text.replacing(ranges: replacements.map { (range: $0.range, text: relabeled($0.markdownUrl, as: text[$0.range])) })
        return Result(text: linked, count: replacements.count)
    }

    /// `markdownLink` (`[Name](address)`) with the matched text as its label, so the prose keeps
    /// its own casing. See CODE_AUDIT_Since_3.0.1 §5.9.
    private static func relabeled(_ markdownLink: String, as label: Substring) -> String {
        guard let addressStart = markdownLink.range(of: "](") else { return markdownLink }
        return "[\(LinkBuilder.escapedLabel(String(label)))" + markdownLink[addressStart.lowerBound...]
    }

    /// A match is a whole word when it isn't glued to a letter or digit on a side where the
    /// reference itself starts or ends with one.
    private static func isWholeWord(_ range: Range<String.Index>, of reference: String, in text: String) -> Bool {
        if let first = reference.first, first.isLetter || first.isNumber,
           range.lowerBound > text.startIndex {
            let previous = text[text.index(before: range.lowerBound)]
            if previous.isLetter || previous.isNumber { return false }
        }
        if let last = reference.last, last.isLetter || last.isNumber,
           range.upperBound < text.endIndex {
            let next = text[range.upperBound]
            if next.isLetter || next.isNumber { return false }
        }
        return true
    }
}
