// @copyright André Trettin

import Foundation

/// A row of a table read from a PDF: the roll or range of rolls and what it gives.
public struct PdfTableRow: Sendable, Equatable {
    /// The rolls as the table prints them: `7`, `1-5`.
    public var key: String
    public var content: String
    /// The rolls this row is for.
    public var rolls: ClosedRange<Int>

    public init(key: String, content: String, rolls: ClosedRange<Int>) {
        self.key = key
        self.content = content
        self.rolls = rolls
    }
}

/// What the check of a table found that makes it doubtful. The table is still made; the person is told.
public enum PdfTableIssue: Sendable, Equatable {
    /// No row for these rolls of the die.
    case missingRolls(ClosedRange<Int>)
    /// Two rows are for the same roll.
    case overlappingRolls(String)
    /// The die is `2W20` and the rows end below 40: the rest of the table was not read.
    case incompleteRolls(highest: Int, expected: Int)
    /// A roll the die cannot give.
    case rollsOutsideDie(String)
    /// A row without a result.
    case emptyResult(String)
    /// The table has no die; it is taken for one because its rolls cover 1 to N.
    case dieInferred
}

/// A dice table that was read from a PDF, checked and in order.
public struct PdfExtractedTable: Sendable, Equatable {
    /// The table's name, as written in the PDF (title and header). Empty when the PDF names none.
    public var name: String
    /// What the table is, as the PDF headers it: the header over the results ("Münzen") when the title names the table.
    public var detail: String
    /// The die that is rolled for it, as dice notation (`W20`, `5W20`), or `nil` when unknown.
    public var die: String?
    public var rows: [PdfTableRow]
    /// The page the table starts on.
    public var page: Int
    public var issues: [PdfTableIssue]

    public init(name: String, detail: String = "", die: String?, rows: [PdfTableRow], page: Int, issues: [PdfTableIssue] = []) {
        self.name = name
        self.detail = detail
        self.die = die
        self.rows = rows
        self.page = page
        self.issues = issues
    }

    /// Nothing doubtful about it.
    public var isClean: Bool { issues.allSatisfy { $0 == .dieInferred } }
}
