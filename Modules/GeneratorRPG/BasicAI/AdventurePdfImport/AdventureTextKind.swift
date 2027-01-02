// @copyright André Trettin

import Foundation

/// What a piece of the text of an adventure PDF is. Phase 2 of "New Adventure from PDF" only
/// labels the text; the Characters, Tables and Maps are made from the labelled text later.
public enum AdventureTextKind: String, Sendable, CaseIterable, Equatable {
    /// Story, rules and boxed text: what stays in the Adventure.
    case adventure
    /// A stat block of a creature or a person.
    case character
    /// A table: a die and what each result gives, or a list of numbered rows.
    case table
    /// The room-by-room description of one level, the key of a map.
    case map
}

/// A run of text of one kind. Every paragraph of the sections is in exactly one segment, in the
/// order of the text: no letter is lost or added by the labelling.
public struct AdventureTextSegment: Sendable, Equatable {
    public internal(set) var kind: AdventureTextKind
    /// The paragraphs, joined with a blank line.
    public internal(set) var text: String
    /// The sections the text comes from. A stat block may start in the section before the one that
    /// names the creature, when the reading order cut the block.
    public internal(set) var sectionRange: ClosedRange<Int>
    /// What the text is called: the creature of a stat block (the title of its section), the title
    /// of a table. `nil` when nothing names it.
    public internal(set) var name: String?
    /// For a map segment, the index of its group in `AdventureClassification.maps`.
    public internal(set) var mapIndex: Int?
    /// 0…1: how sure the rule is. Text that no rule picked is `adventure` with 0.5.
    public internal(set) var confidence: Double
    /// Why the label was given, for people (a test failure, a later preview).
    public internal(set) var evidence: [String]
}

/// The sections that describe the rooms of one level.
public struct AdventureMapGroup: Sendable, Equatable {
    /// The level ("Erdgeschoss", "5. Stock"); `nil` for rooms that no level title leads.
    public internal(set) var name: String?
    /// Indices into `AdventureText.sections`.
    public internal(set) var sectionIndices: [Int]
    public internal(set) var evidence: [String]
    /// Text of the level that stands in a section of another kind: the reading order put the stat block of a creature between
    /// the columns of the level, and the text that goes on after it is a paragraph of the creature's section.
    public internal(set) var extra: [AdventureMapExtraText] = []
    /// The reading order split the numbering of the rooms (columns of a one-page dungeon): they are listed by number.
    public internal(set) var isInterleaved = false
}

/// A paragraph that continues the text of a level but stands in the section of a creature behind it.
public struct AdventureMapExtraText: Sendable, Equatable {
    /// The index in `AdventureClassification.segments` of the paragraph (a segment of its own, labelled `map`).
    public internal(set) var segmentIndex: Int
    /// The section the paragraph stands in.
    public internal(set) var sectionIndex: Int
    public internal(set) var text: String
}

public struct AdventureClassification: Sendable, Equatable {
    public internal(set) var segments: [AdventureTextSegment]
    public internal(set) var maps: [AdventureMapGroup]
    /// For each section the index in `segments` of each of its paragraphs, in order (see `AdventureTextSection.paragraphs`).
    public internal(set) var paragraphSegments: [[Int]] = []

    public func segments(of kind: AdventureTextKind) -> [AdventureTextSegment] {
        segments.filter { $0.kind == kind }
    }
}

extension AdventureTextSection {
    /// The paragraphs of the content: the parts between blank lines. This is the unit the classification labels.
    public var paragraphs: [String] {
        content.components(separatedBy: "\n\n").filter { !$0.isEmpty }
    }
}

extension AdventureClassification {
    /// The paragraphs of section `index` with the segment each is in. Empty when the classification does not know the
    /// section (it was made from other text).
    public func paragraphs(ofSection index: Int, in text: AdventureText) -> [(text: String, segmentIndex: Int)] {
        guard text.sections.indices.contains(index), paragraphSegments.indices.contains(index) else { return [] }
        let paragraphs = text.sections[index].paragraphs
        guard paragraphs.count == paragraphSegments[index].count else { return [] }
        return Array(zip(paragraphs, paragraphSegments[index]))
    }

    /// The indices of the sections that hold a segment of `kind`.
    public func sectionIndices(of kind: AdventureTextKind) -> [Int] {
        Array(Set(segments(of: kind).flatMap { $0.sectionRange })).sorted()
    }

    /// The pages of the sections that hold a segment of `kind` (a section of a table may start on the page before it).
    public func pages(of kind: AdventureTextKind, in text: AdventureText) -> Set<Int> {
        var pages = Set<Int>()
        for index in sectionIndices(of: kind) where text.sections.indices.contains(index) {
            let section = text.sections[index]
            pages.formUnion(section.firstPage...max(section.firstPage, section.lastPage))
        }
        return pages
    }

    /// The section a table on `page` belongs to: the first section of a table that stands on the page, else the first
    /// section that does. `nil` when no section does.
    public func sectionIndex(ofTableOnPage page: Int, in text: AdventureText) -> Int? {
        func stands(_ index: Int) -> Bool {
            text.sections.indices.contains(index) && (text.sections[index].firstPage...max(text.sections[index].firstPage, text.sections[index].lastPage)).contains(page)
        }
        return sectionIndices(of: .table).first(where: stands) ?? text.sections.indices.first(where: stands)
    }
}
