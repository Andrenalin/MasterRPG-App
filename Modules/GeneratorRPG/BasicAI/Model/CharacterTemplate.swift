// @copyright André Trettin

import Foundation

/// The structure of a reference Character that a character sheet PDF is read into: sections
/// (the groups of the reference), each with the entries the sheet is expected to fill. The
/// Character module builds it from the reference; this module never sees `ValueModel`.
public struct CharacterTemplate: Sendable, Equatable {
    public enum ValueKind: String, Sendable, Equatable, CaseIterable {
        case text
        case number
        case decimal
        case selection

        /// Whether the value is a number the sheet must give as a number.
        var isNumeric: Bool { self == .number || self == .decimal }
    }

    public struct Entry: Sendable, Equatable {
        public init(name: String, kind: ValueKind, supportsDice: Bool, example: String = "", formula: Formula? = nil) {
            self.name = name
            self.kind = kind
            self.supportsDice = supportsDice
            self.example = example
            self.formula = formula
        }

        public let name: String
        public let kind: ValueKind
        /// The reference entry carries dice, so this one may get dice too.
        public let supportsDice: Bool
        /// A short value of the reference, to show what an entry looks like; may be empty.
        public let example: String
        /// The reference's number is calculated from other entries of it; `nil` for a plain value.
        public let formula: Formula?
    }

    /// The reference's value link: a formula with `{0}`, `{1}` … where it links to other entries
    /// of the reference, and the names of those entries.
    public struct Formula: Sendable, Equatable {
        public init(text: String, referenceNames: [String]) {
            self.text = text
            self.referenceNames = referenceNames
        }

        public let text: String
        public let referenceNames: [String]
    }

    public struct Section: Sendable, Equatable, Identifiable {
        public init(id: UUID = UUID(), title: String, entries: [Entry], tableIds: [UUID] = []) {
            self.id = id
            self.title = title
            self.entries = entries
            self.tableIds = tableIds
        }

        public let id: UUID
        /// The group's name; empty for the entries that stand outside any group.
        public let title: String
        public let entries: [Entry]
        /// The tables of the library the reference's entries of this group link to: the sheet's
        /// entries of the group most likely link to the same ones.
        public let tableIds: [UUID]
    }

    public init(sections: [Section]) {
        self.sections = sections
    }

    public let sections: [Section]

    /// The longest example passed to the model.
    public static let maximumExampleLength = 40

    /// `value` as an example: one line, cut at `maximumExampleLength`, markdown links reduced to
    /// their labels so no address uses up the model's input.
    public static func example(from value: String) -> String {
        let reduced = value.replacing(#/\[([^\]]*)\]\([^)]*\)/#) { String($0.output.1) }
        let line = reduced.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return String(line.prefix(maximumExampleLength))
    }

    public var entryCount: Int { sections.reduce(0) { $0 + $1.entries.count } }
}
