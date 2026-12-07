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
}

public struct AdventureClassification: Sendable, Equatable {
    public internal(set) var segments: [AdventureTextSegment]
    public internal(set) var maps: [AdventureMapGroup]

    public func segments(of kind: AdventureTextKind) -> [AdventureTextSegment] {
        segments.filter { $0.kind == kind }
    }
}
