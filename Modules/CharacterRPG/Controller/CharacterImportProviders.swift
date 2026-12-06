// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import DiceRPG
import Foundation
import GeneratorRPG
import TableRPG

/// The Table module as the import's `findTableLinks` tool sees it: the tables of the library
/// whose name or tags match a word, best match first.
@MainActor
struct CharacterTableImportLookup: CharacterImportTableLookup {
    let tableRoot: TableRootModel

    func tableLinks(matching query: String, limit: Int) async -> [CharacterTableLink] {
        let controller = tableRoot.itemControllable
        var matches: [(rank: Int, name: String, markdown: String)] = []
        for itemId in controller.itemDataModel.items {
            guard let item = controller.itemSync(for: itemId), !item.isHidden, !item.specialCategory else { continue }
            guard let rank = Self.rank(name: item.name, tags: item.tags, query: query) else { continue }
            matches.append((rank, item.name, item.url(linkNumber: 0)))
        }
        return matches
            .sorted { ($0.rank, $0.name) < ($1.rank, $1.name) }
            .prefix(limit)
            .map { CharacterTableLink(name: $0.name, markdown: $0.markdown) }
    }

    /// 0 for the name itself, 1 for a name that starts with the query, 2 for a name that contains
    /// it, 3 for a tag that does; `nil` when nothing matches.
    static func rank(name: String, tags: [String], query: String) -> Int? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        if name.compare(query, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame { return 0 }
        if name.localizedStandardContains(query) {
            return name.range(of: query, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil ? 1 : 2
        }
        return tags.contains { $0.localizedStandardContains(query) } ? 3 : nil
    }
}

/// The Dice module as the import's `resolveDice` tool sees it. It finds a dice item with the
/// formula's notation and otherwise reserves an id for a new one; nothing is created before the
/// import is accepted.
@MainActor
struct CharacterDiceImportLookup: CharacterImportDiceLookup {
    let diceRoot: DiceRootModel

    func resolveDice(formula: String) async -> CharacterDiceResolution? {
        guard let expression = DiceExpression(formula) else { return nil }
        let controller = diceRoot.itemControllable
        for itemId in controller.itemDataModel.items {
            guard let dice = controller.itemSync(for: itemId) as? DiceModel,
                  !dice.isHidden, !dice.specialCategory,
                  dice.inlineText == expression.text else { continue }
            return CharacterDiceResolution(id: dice.id, text: expression.text, isExisting: true)
        }
        return CharacterDiceResolution(id: UUID(), text: expression.text, isExisting: false)
    }
}

#endif
