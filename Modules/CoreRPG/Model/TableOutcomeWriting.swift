// @copyright André Trettin

import Foundation

/// One table of a finished table generation: what was rolled or picked on it, and the tables that
/// result rolled in turn. The input of `TableOutcomeWriting`.
public struct TableOutcomeNode: Equatable, Hashable, Codable, Sendable {
    public init(
        title: String,
        result: String,
        children: [TableOutcomeNode] = [],
        link: String? = nil,
        onlyLinksTables: Bool = false
    ) {
        self.title = title
        self.result = result
        self.children = children
        self.link = link
        self.onlyLinksTables = onlyLinksTables
    }

    /// What was rolled on: the label of the link that rolled this table (it often says more than
    /// the table's own name, "E1: Magische Effekte: Bonus" against "Beutetabelle E1"), else the
    /// table's name.
    public let title: String
    /// The text of the picked entry, without the links to the tables in `children`.
    public let result: String
    /// The tables this result rolled, in the order of its links.
    public let children: [TableOutcomeNode]
    /// The address of the picked entry (`RPG://TABLES/0/<table id>/<entry id>`), so an outcome
    /// can link the entry it names; `nil` when unknown.
    public let link: String?
    /// Whether the picked entry only links the tables in `children`: its `result` is its name, a
    /// choice of tables ("Gegenstände" in "E: Magische Effekte"), not a detail.
    public let onlyLinksTables: Bool
}

/// A table generation's result written for people: a short name for what was generated and its
/// details as named groups, e.g. "Magischer Flegel der Schnelligkeit" with "Bonus" / "+2" and
/// "Freiaktion" / "Waffe ziehen".
public struct TableReadableOutcome: Equatable, Hashable, Codable, Sendable {
    /// One detail of the outcome: what it is ("Bonus") and its value ("+2"). The name may be
    /// empty when the value says it all.
    public struct Group: Equatable, Hashable, Codable, Sendable {
        public init(name: String, content: String) {
            self.name = name
            self.content = content
        }

        public let name: String
        public let content: String

        /// "Bonus: +2", or the content alone without a name.
        public var text: String {
            name.isEmpty ? content : "\(name): \(content)"
        }
    }

    public init(name: String, groups: [Group]) {
        self.name = name
        self.groups = groups
    }

    /// An outcome whose details are one unnamed group, none when `content` is empty.
    public init(name: String, content: String) {
        self.init(name: name, groups: content.isEmpty ? [] : [Group(name: "", content: content)])
    }

    public let name: String
    public let groups: [Group]

    /// The groups as one text, "Bonus: +2; Freiaktion: Waffe ziehen": a group's content may
    /// contain commas itself.
    public var content: String {
        groups.map(\.text).joined(separator: "; ")
    }
}

/// Writes a `TableReadableOutcome` from the tables of a finished generation. GeneratorRPG's
/// `TableOutcomeWriter` uses Apple Intelligence; it does not exist on tvOS.
public protocol TableOutcomeWriting: Sendable {
    /// Whether the writer can run on this device now (Apple Intelligence on and ready).
    var isAvailable: Bool { get }

    /// The readable outcome of `nodes`, rolled on the table `tableName`; `nil` when no usable text
    /// came back. Throws when the model fails, `CancellationError` when cancelled.
    func readableOutcome(tableName: String, nodes: [TableOutcomeNode]) async throws -> TableReadableOutcome?

    /// `thing` with the word "magic" before it, in the language of `thing` and agreeing with it
    /// ("Hammer" → "Magischer Hammer", "Kurzschwert" → "Magisches Kurzschwert"), for a simple
    /// roll with a bonus (`TableOutcomeSimplifier`). `nil` when no usable answer came back.
    func magicName(of thing: String) async throws -> String?
}

public extension TableOutcomeWriting {
    func magicName(of thing: String) async throws -> String? { nil }
}
