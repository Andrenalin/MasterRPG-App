// @copyright André Trettin

import CoreRPG
import Foundation

/// How a picked entry reads in the generation outcome. An entry of a list table that only links
/// the tables to roll next ("Rüstungen" with the content "[E1: Magische Effekte: Bonus](…),
/// [E2: …](…)") is named by its name: its content only repeats the names of the tables shown
/// under it.
enum TableGenerationOutcomeText {
    /// The text shown for `entry` in the plain outcome and the outcome sheet: its content with
    /// every link reduced to its label, or its name when the content is empty or only links the
    /// tables the generation rolls next (unless that name is just a roll range like "2-17").
    static func displayText(for entry: TableGenerationEntry) -> String {
        if onlyLinksTables(entry) {
            return trimmed(entry.name.withoutLink())
        }
        let name = trimmed(entry.name.withoutLink())
        let content = trimmed(entry.content.withoutLink())
        return content.isEmpty ? name : content
    }

    /// Whether `entry` is named ("Gegenstände", not a roll range like "2-17") and its content
    /// only links the tables the generation rolls next: a choice of tables, not a result.
    static func onlyLinksTables(_ entry: TableGenerationEntry) -> Bool {
        !entry.tableLinks.isEmpty && !trimmed(entry.name.withoutLink()).isEmpty && !isRollRange(entry.name)
            && withoutTableLinks(entry.content).isEmpty
    }

    /// The text of `entry` for the outcome writer: its name and its content without the links to
    /// the tables rolled next (the writer gets those tables as nested nodes) and without the range
    /// line of a Foundry import. A name that is only a roll range is left out. Empty when nothing
    /// is left: the nested tables are the whole result then.
    static func writerText(for entry: TableGenerationEntry) -> String {
        let content = withoutTableLinks(withoutImportedRange(entry.content))
        let name = trimmed(entry.name.withoutLink())
        if name.isEmpty || isRollRange(entry.name) {
            return content
        }
        if content.isEmpty || content.caseInsensitiveCompare(name) == .orderedSame {
            return name
        }
        return "\(name): \(content)"
    }

    /// `text` without the links that roll another table (`RPG://TABLES/<n>/<table id>`), every
    /// other link (a Dice, a table entry) reduced to its label, with the commas and "&" left
    /// between removed links tidied away.
    static func withoutTableLinks(_ text: String) -> String {
        let replaced = text
            .replacing("`", with: "")
            .replacing(LinkBuilder.markdownLinkPattern) { match in
                isTableLink(String(match.output.target)) ? " " : LinkBuilder.unescapedLabel(String(match.output.label))
            }
        // Collapse whitespace, then the separators the removed links left behind: "a , , b",
        // a separator at either end, a separator right after another.
        var result = replaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        result = result.replacing(#/\s+([,;])/#) { $0.output.1 }
        while let match = result.firstMatch(of: #/([,;&])\s*[,;&]/#) {
            result.replaceSubrange(match.range, with: match.output.1)
        }
        return trimmed(result, extra: ",;&/")
    }

    /// A written outcome group as shown on the card: its name in bold with a colon, then its
    /// content; the content alone without a name.
    static func attributedText(for group: TableReadableOutcome.Group) -> AttributedString {
        guard !group.name.isEmpty else { return AttributedString(group.content) }
        var name = AttributedString("\(group.name): ")
        name.inlinePresentationIntent = .stronglyEmphasized
        return name + AttributedString(group.content)
    }

    /// Whether `name` is nothing but a roll range ("2-17", "**20**", "96–00"): such a name says
    /// which roll picks the entry, not what it is.
    static func isRollRange(_ name: String) -> Bool {
        let stripped = trimmed(name, extra: "*`[]()")
        guard !stripped.isEmpty else { return false }
        return stripped.allSatisfy { ($0.isASCII && $0.isNumber) || $0.isWhitespace || "-–—".contains($0) }
            && TableRollRange.selectorRange(for: stripped) != nil
    }

    /// Whether a link target rolls a whole table, as `TableGenerationController` reads them.
    private static func isTableLink(_ target: String) -> Bool {
        guard let url = URL(string: target),
              url.scheme?.caseInsensitiveCompare(URL.appScheme) == .orderedSame,
              url.host()?.caseInsensitiveCompare("TABLES") == .orderedSame else {
            return false
        }
        let components = url.pathComponents.filter { $0 != "/" }
        return components.count == 2 && UUID(uuidString: components[1]) != nil
    }

    private static func withoutImportedRange(_ content: String) -> String {
        content
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.hasPrefix(TableRollRange.importedRangePrefix) }
            .joined(separator: "\n")
    }

    private static func trimmed(_ text: String, extra: String = "") -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: extra)))
    }
}
