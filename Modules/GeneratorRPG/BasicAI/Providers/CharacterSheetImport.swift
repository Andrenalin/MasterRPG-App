// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// The whole import of a sheet, in its phases. Each phase works by itself and without a model;
/// a reference Character is optional and only adds its words and its order.
///
/// 1. Pairs: `CharacterSheetGeometryReader` (the sheet's written name–value pairs).
/// 2. Groups: `CharacterSheetGrouping`.
/// 3. Order: `CharacterSheetOrdering`.
/// 4. Links to table entries: `CharacterSheetLinks`.
/// 5. Dice: `CharacterSheetDice`.
public enum CharacterSheetImport {
    /// - Parameters:
    ///   - template: the reference Character, when the user chose one.
    ///   - tableLookup: the library's tables, for the links; no links without it.
    ///   - diceLookup: the library's dice, for the dice; no dice without it.
    @MainActor
    public static func result(
        from pairs: [CharacterSheetPair],
        template: CharacterTemplate? = nil,
        tableLookup: (any CharacterImportTableLookup)? = nil,
        diceLookup: (any CharacterImportDiceLookup)? = nil
    ) async -> CharacterImportResult {
        let grouped = CharacterSheetGrouping.group(pairs, template: template)
        let ordered = CharacterSheetOrdering.ordered(grouped, template: template)
        var groups = CharacterSheetEntries.entries(of: ordered)
        if let tableLookup { await CharacterSheetLinks.apply(to: &groups, lookup: tableLookup) }
        var pendingDice: [CharacterImportResult.PendingDice] = []
        if let diceLookup { pendingDice = await CharacterSheetDice.apply(to: &groups, lookup: diceLookup) }
        return CharacterSheetEntries.result(from: groups, pendingDice: pendingDice)
    }
}

#endif
