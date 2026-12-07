// @copyright André Trettin

import Foundation

/// One entry of a list table read from a PDF: a name and what the PDF says about it.
public struct PdfListEntry: Sendable, Equatable {
    public var name: String
    public var content: String

    public init(name: String, content: String) {
        self.name = name
        self.content = content
    }
}

/// What the check of a list found that makes it doubtful. The list is still made; the person is told.
public enum PdfListIssue: Sendable, Equatable {
    /// An entry the PDF gives no text for.
    case emptyContent(String)
    /// Two entries have this name (the entries are kept).
    case duplicateName(String)
}

/// A list table that was read from a PDF: entries with a name and a text, no die.
public struct PdfExtractedList: Sendable, Equatable {
    /// The name as the PDF titles the list, written like a name. Empty when the PDF names none.
    public var name: String
    /// Notes the PDF prints under or around the list (the footnotes of a price table).
    public var note: String
    public var entries: [PdfListEntry]
    /// The page the list starts on.
    public var page: Int
    public var issues: [PdfListIssue]

    public init(name: String, note: String = "", entries: [PdfListEntry], page: Int, issues: [PdfListIssue] = []) {
        self.name = name
        self.note = note
        self.entries = entries
        self.page = page
        self.issues = issues
    }

    public var isClean: Bool { issues.isEmpty }
}

/// Everything "New Table from PDF" found in a PDF.
public struct PdfExtractedTables: Sendable, Equatable {
    /// Tables with a die and a result for each roll.
    public var dice: [PdfExtractedTable]
    /// Lists of entries.
    public var lists: [PdfExtractedList]

    public init(dice: [PdfExtractedTable] = [], lists: [PdfExtractedList] = []) {
        self.dice = dice
        self.lists = lists
    }

    public var isEmpty: Bool { dice.isEmpty && lists.isEmpty }
    public var count: Int { dice.count + lists.count }
}

/// A list as the finders read it from one page, before the check.
struct TablePdfListDraft: Sendable, Equatable {
    var page: Int
    /// As printed ("RÜSTUNGEN"); empty when the page prints none.
    var title: String
    var entries: [PdfListEntry]
    var note: String
    /// Where the list stands on the page.
    var bounds: CGRect
    /// A cell has no text although the table has a place for it: the text layer lost it, and reading the page
    /// again with Vision may bring it back.
    var isDamaged = false
}
