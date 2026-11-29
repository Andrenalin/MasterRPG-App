// @copyright André Trettin

import Foundation

public struct LinkReplaceModel: Hashable, Sendable {
    public init(name: String, module: NetworkModules, linkNumber: Int, itemId: UUID, entryId: UUID?, markDown: String, originalMarkDown: String? = nil, command: String?, range: Range<String.Index>) {
        self.name = name
        self.module = module
        self.linkNumber = linkNumber
        self.itemId = itemId
        self.entryId = entryId
        self.markDown = markDown
        self.originalMarkDown = originalMarkDown ?? markDown
        self.command = command
        self.range = range
    }

    public let name: String
    public let module: NetworkModules
    public let linkNumber: Int
    public let itemId: UUID
    public let entryId: UUID?
    public let markDown: String
    /// The link as the text holds it; differs from `markDown` when the stored link number is
    /// stale. A repair replaces this one. See CODE_AUDIT_30 §5.15.
    public let originalMarkDown: String
    public let command: String?
    public let range: Range<String.Index>

    var icon: String {
        if let command {
            LinkType(rawValue: command)?.icon ?? "questionmark.app.fill"
        } else {
            module.icon
        }
    }
}
