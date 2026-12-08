// @copyright André Trettin

import Foundation

/// One table of a finished table generation: what was rolled or picked on it, and the tables that
/// result rolled in turn. The input of `TableOutcomeWriting`.
public struct TableOutcomeNode: Equatable, Hashable, Codable, Sendable {
    public init(title: String, result: String, children: [TableOutcomeNode] = []) {
        self.title = title
        self.result = result
        self.children = children
    }

    /// What was rolled on: the label of the link that rolled this table (it often says more than
    /// the table's own name, "E1: Magische Effekte: Bonus" against "Beutetabelle E1"), else the
    /// table's name.
    public let title: String
    /// The text of the picked entry, without the links to the tables in `children`.
    public let result: String
    /// The tables this result rolled, in the order of its links.
    public let children: [TableOutcomeNode]
}

/// A table generation's result written for people: a short name for what was generated and its
/// details, e.g. "Rüstung" and "magisch +1" for armor rolled on a loot table with a +1 bonus and
/// no further effect.
public struct TableReadableOutcome: Equatable, Hashable, Codable, Sendable {
    public init(name: String, content: String) {
        self.name = name
        self.content = content
    }

    public let name: String
    public let content: String
}

/// Writes a `TableReadableOutcome` from the tables of a finished generation. GeneratorRPG's
/// `TableOutcomeWriter` uses Apple Intelligence; it does not exist on tvOS.
public protocol TableOutcomeWriting: Sendable {
    /// Whether the writer can run on this device now (Apple Intelligence on and ready).
    var isAvailable: Bool { get }

    /// The readable outcome of `nodes`, rolled on the table `tableName`; `nil` when no usable text
    /// came back. Throws when the model fails, `CancellationError` when cancelled.
    func readableOutcome(tableName: String, nodes: [TableOutcomeNode]) async throws -> TableReadableOutcome?
}
