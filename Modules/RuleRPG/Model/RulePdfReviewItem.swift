// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import TableRPG
import Foundation
import GeneratorRPG
import PdfRPG

/// What "New Rule from PDF" made that the user can check afterwards: one Rule, Character or Table.
struct RuleReviewItem: Identifiable, Sendable, Equatable {
    /// The kinds in the order of the review.
    enum Kind: Int, CaseIterable, Sendable {
        case rule, character, table
    }

    let id: UUID
    var kind: Kind
    /// The id of the Rule, Character or Table.
    var itemId: UUID
    /// The Photo of the portrait of a Character: it goes with it.
    var photoId: UUID?
    /// The Dice the import made for a Table: it goes with it when no other Table rolls it.
    var diceId: UUID?
    var name: String
    /// The first page of the item, 1-based.
    var page: Int
    /// Where it was found. Empty when only the page is known.
    var areas: [PdfPageArea]
    /// The places of the steps of a Rule, by the id of the entry.
    var entryAreas: [UUID: [PdfPageArea]]
    /// The link to a Table as the steps of the Rules write it; `nil` for a Rule.
    var link: String?

    init(
        kind: Kind, itemId: UUID, name: String, page: Int, areas: [PdfPageArea] = [], entryAreas: [UUID: [PdfPageArea]] = [:],
        link: String? = nil, photoId: UUID? = nil
    ) {
        id = UUID()
        self.kind = kind
        self.itemId = itemId
        self.photoId = photoId
        self.name = name
        self.page = page
        self.areas = areas
        self.entryAreas = entryAreas
        self.link = link
    }
}

/// Why a chapter, or a part of it, was saved as it is written instead of as steps.
enum RulePdfPlainReason: Sendable, Hashable {
    case unavailable
    case quotaReached
    case failed
}

/// A chapter with the steps a Rule is made of.
struct RulePdfWrittenChapter: Sendable, Equatable {
    var chapter: RulePdfChapter
    var steps: [RulePdfStep]
    /// `nil` when all steps were written by the model.
    var plainReason: RulePdfPlainReason?
}

/// What the save of an import hands back.
struct RulePdfImportResult: Sendable, Equatable {
    var items: [RuleReviewItem] = []
    /// What the import took from the library instead of making it.
    var reuse = ImportReuse()
}

/// What the first step of an import saved: the Tables, the Rules and the blueprint. The monsters and the descriptions come
/// in the second step.
struct RulePdfSavedRules {
    /// What a Rule that was made needs for its description and tags.
    struct MadeRule: Sendable, Equatable {
        var id: UUID
        var kind: RulePdfChapterKind
        var page: Int
    }

    /// The items saved so far.
    var result = RulePdfImportResult()
    var madeRules: [MadeRule] = []
    var tables: [TablePdfImportedTable] = []
    /// The blueprint Character the monsters are copies of, to be changed before they are added; `nil` without monsters to
    /// add or a blueprint.
    var blueprintId: UUID?
}

/// What the review needs of a finished import.
struct RulePdfReviewSession: Sendable, Equatable {
    var pdfId: UUID
    /// The name of the PDF: the folders of the import are named like it.
    var name: String
    var items: [RuleReviewItem]
    /// What the import took from the library: the review never deletes it.
    var reuse = ImportReuse()
}

/// Where on its pages something of a book was found, for the review to mark.
enum RulePdfAreas {
    /// The places of the paragraphs `indices` of `chapter`.
    static func areas(ofParagraphs indices: [Int], in chapter: RulePdfChapter) -> [PdfPageArea] {
        indices.filter { chapter.paragraphs.indices.contains($0) }.flatMap { index in
            chapter.paragraphs[index].places.map { PdfPageArea(page: $0.page, rect: $0.bounds) }
        }
    }

    /// The places of a table that starts on `page`: the text blocks of that page and the two after it that have its title or
    /// one of its entries (`probes`). The table reader does not keep where it read.
    static func areas(ofTableOnPage page: Int, title: String, probes: [String], in text: AdventureText) -> [PdfPageArea] {
        let title = normalized(title)
        let probes = probes.map { String(normalized($0).prefix(probeLength)) }.filter { $0.count >= minimumProbeLength }
        let pages = page...(page + 2)
        return text.sections.flatMap(\.regions).filter { region in
            guard pages.contains(region.page) else { return false }
            let block = normalized(region.text)
            guard !block.isEmpty else { return false }
            if region.page == page, !title.isEmpty, block == title { return true }
            return probes.contains { block.contains($0) }
        }
        .map { PdfPageArea(page: $0.page, rect: $0.bounds) }
    }

    private static let probeLength = 24
    /// A shorter entry ("Ja") stands in too many places to tell where the table is.
    private static let minimumProbeLength = 6

    private static func normalized(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// The links to Tables in the steps of the Rules, when the review removes or renames a Table.
enum RulePdfLinks {
    /// Between the links of a line of links.
    static let separator = " · "

    /// `step` with the link `old` of its Tables replaced by `new`, or, without `new`, without that Table. A step that was
    /// only about the Table is gone with it.
    static func replacing(_ old: String, with new: String?, in step: RuleStep) -> RuleStep? {
        guard step.tables.contains(where: { $0.link == old }) else { return step }
        var step = step
        if let new {
            step.tables = step.tables.map { $0.link == old ? RuleStepTable(link: new, condition: $0.condition) : $0 }
            return step
        }
        step.tables.removeAll { $0.link == old }
        return step.tables.isEmpty && step.options.isEmpty ? nil : step
    }

    /// `content` with the link `old` replaced by `new`, or, without `new`, taken out with its separator. A line of links
    /// that has none left goes with its label ("Tables:").
    static func replacing(_ old: String, with new: String?, in content: String) -> String {
        if let new { return content.replacingOccurrences(of: old, with: new) }
        guard content.contains(old) else { return content }
        let lines = content.components(separatedBy: "\n").compactMap { line -> String? in
            guard line.contains(old) else { return line }
            var rest = line.replacingOccurrences(of: separator + old, with: "")
            rest = rest.replacingOccurrences(of: old + separator, with: "")
            guard rest.contains(old) else { return rest }
            rest = rest.replacingOccurrences(of: old, with: "").trimmingCharacters(in: .whitespaces)
            return rest.isEmpty || rest.hasSuffix(":") ? nil : rest
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

#endif
