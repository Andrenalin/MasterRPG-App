// @copyright André Trettin

import Foundation

/// Checks the lists the finders read and puts them in the shape the Table module saves: a name, entries with a name
/// and a text, in the order the PDF prints them (a list has no roll to order by).
enum TablePdfListValidator {
    static func lists(from drafts: [TablePdfListDraft]) -> [PdfExtractedList] {
        var seen = Set<String>()
        return drafts.compactMap { draft -> PdfExtractedList? in
            guard let list = list(from: draft) else { return nil }
            // The same list found twice (a table repeated on a page and in a box) is made once.
            let key = list.name + "\n" + list.entries.map { $0.name + "\t" + $0.content }.joined(separator: "\n")
            return seen.insert(key).inserted ? list : nil
        }
    }

    static func list(from draft: TablePdfListDraft) -> PdfExtractedList? {
        let entries = draft.entries.compactMap { entry -> PdfListEntry? in
            let name = clean(name: entry.name)
            guard !name.isEmpty else { return nil }
            return PdfListEntry(name: name, content: TablePdfValidator.clean(entry.content))
        }
        guard entries.count >= minimumEntries, !isFrontMatter(title: draft.title, names: entries.map(\.name)), !isStatBlockList(entries) else { return nil }
        var issues: [PdfListIssue] = []
        var names = Set<String>()
        for entry in entries {
            if entry.content.isEmpty { issues.append(.emptyContent(entry.name)) }
            if !names.insert(entry.name.lowercased()).inserted { issues.append(.duplicateName(entry.name)) }
        }
        var title = TablePdfNaming.cased(draft.title).trimmingCharacters(in: CharacterSet(charactersIn: " :"))
        // Vision reads a picture on the page as a few odd characters: that is no title.
        if title.filter({ $0.isLetter && ($0.isASCII || "äöüÄÖÜß".contains($0)) }).count < minimumTitleLetters { title = "" }
        return PdfExtractedList(name: title, note: TablePdfValidator.clean(draft.note), entries: entries, page: draft.page, issues: issues)
    }

    // MARK: - Stat blocks

    /// Creatures and persons are Characters, not Tables: a list whose entries are stat blocks (labels like `KÖR: 8 AGI: 7`
    /// in the text) is the bestiary or the cast of an adventure. The adventure reader labels these blocks first; this is
    /// the check for a block it missed.
    static func isStatBlockList(_ entries: [PdfListEntry]) -> Bool {
        let blocks = entries.filter { AdventureStatBlockRules.labels(in: $0.content + " " + $0.name).count >= AdventureStatBlockRules.minimumLabels }
        return !entries.isEmpty && blocks.count * 2 >= entries.count
    }

    // MARK: - Front matter

    /// Titles of the pages before the book: who made it, under which licence, what is in it. They read like a list of
    /// names with a text, but they are text of the adventure or the book.
    private static let frontMatterTitles = [
        "impressum", "imprint", "credits", "colophon", "copyright", "lizenz", "license", "licence", "creative commons",
        "danksagung", "acknowledg", "inhaltsverzeichnis", "inhalt", "table of contents", "contents", "open game",
    ]
    /// What a credits page names in front of the people ("Autoren: …", "Covermotiv: …").
    private static let creditRoles = [
        "autor", "author", "lektor", "korrektor", "layout", "illustrat", "cover", "karte", "kartograf", "cartograph", "satz",
        "redaktion", "editor", "übersetz", "translat", "grafik", "graphic", "playtest", "testspiel", "design", "art direction",
        "proofread", "produktion", "verlag", "publisher",
    ]

    /// A credits page names at least this many people; two names with a word like "Satz" in them are no credits.
    private static let minimumCreditNames = 3

    /// A list of the credits or of the licence, or the contents of the book: no table.
    static func isFrontMatter(title: String, names: [String]) -> Bool {
        let folded = AdventureStatBlockRules.fold(title)
        if frontMatterTitles.map(AdventureStatBlockRules.fold).contains(where: { folded.hasPrefix($0) || folded.contains(" " + $0) }) { return true }
        // No title (it stands in a box or is a picture): the names of the entries are roles of people.
        let roles = names.filter { name in
            let folded = AdventureStatBlockRules.fold(name)
            return creditRoles.contains { folded.contains(AdventureStatBlockRules.fold($0)) }
        }
        return names.count >= minimumCreditNames && roles.count * 2 >= names.count
    }

    /// The name of an entry on one line, without the colon of a definition ("Stärke (ST):").
    static func clean(name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " :"))
    }

    /// A title has at least this many letters.
    static let minimumTitleLetters = 3
    /// A list has at least this many entries.
    static let minimumEntries = 2
}
