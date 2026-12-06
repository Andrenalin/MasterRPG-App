// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Phase 5: dice. An entry whose value has a dice formula (`1W6+2`, `2d10`, `W20`) gets the dice
/// item of that formula: an existing one of the library, or a new one the caller creates when the
/// result is accepted. The formula is read from the written text by code; the provider says
/// whether it is dice notation. No model.
enum CharacterSheetDice {
    @MainActor
    static func apply(to groups: inout [CharacterSheetEntries.GroupEntries], lookup: any CharacterImportDiceLookup) async -> [CharacterImportResult.PendingDice] {
        var pending: [String: CharacterImportResult.PendingDice] = [:]
        var order: [String] = []
        var cache: [String: CharacterDiceResolution?] = [:]
        for groupIndex in groups.indices {
            for entryIndex in groups[groupIndex].entries.indices {
                let entry = groups[groupIndex].entries[entryIndex]
                guard entry.diceId == nil, let formula = Self.formula(in: entry.value) else { continue }
                let resolution: CharacterDiceResolution?
                if let cached = cache[formula] {
                    resolution = cached
                } else {
                    resolution = await lookup.resolveDice(formula: formula)
                    cache[formula] = resolution
                }
                guard let resolution else { continue }
                var id = resolution.id
                if !resolution.isExisting {
                    if let known = pending[resolution.text] {
                        id = known.id
                    } else {
                        pending[resolution.text] = CharacterImportResult.PendingDice(id: resolution.id, text: resolution.text)
                        order.append(resolution.text)
                    }
                }
                groups[groupIndex].entries[entryIndex] = CharacterImportResult.Entry(
                    name: entry.name, kind: entry.kind, value: entry.value, diceId: id, isExtra: entry.isExtra
                )
            }
        }
        return order.compactMap { pending[$0] }
    }

    /// The first dice formula in `text`, such as `1W6+8`, `2d10` or `W20`, as a word of its own.
    static func formula(in text: String) -> String? {
        guard let match = text.firstMatch(of: #/\b\d*[dDwW]\d+(?:\s*[+\-]\s*\d+)?\b/#) else { return nil }
        return String(match.output)
    }
}

#endif
