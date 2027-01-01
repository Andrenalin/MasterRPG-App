// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// The whole import of a sheet, in its phases. Each phase works by itself and without a model;
/// a reference Character is optional and only adds its words and its order.
///
/// 1. Pairs: `CharacterSheetGeometryReader` (the sheet's written name–value pairs).
/// 2. Groups: `CharacterSheetGrouping`.
/// 3. Order: `CharacterSheetOrdering`.
/// 4. Links to table entries: `CharacterSheetLinks` (the entry's name becomes the link).
/// 5. Value links, only for a reference Character's calculated numbers and only when the sheet's
///    numbers prove them: `CharacterSheetValueLinks`.
/// 6. Dice: `CharacterSheetDice`.
public enum CharacterSheetImport {
    /// The labels under which a sheet writes the Character's name, folded.
    private static let nameLabels: Set<String> = ["name", "charaktername", "name des charakters", "charakter", "character name", "character"]

    /// The name the sheet gives the Character, when it has one written in.
    public static func characterName(in pairs: [CharacterSheetPair]) -> String? {
        for pair in pairs where pair.table.isEmpty && nameLabels.contains(CharacterSheetVocabulary.key(of: pair.label)) {
            let name = pair.value.trimmingCharacters(in: .whitespacesAndNewlines)
            // A sentence or a number is no name: the label stands beside something else.
            if name.contains(where: \.isLetter), name.split(separator: " ").count <= 6, !CharacterSheetPairVerifier.isPlaceholder(name) { return name }
        }
        return nil
    }

    /// - Parameters:
    ///   - template: the reference Character, when the user chose one.
    ///   - tableLookup: the library's tables, for the links; no links without it.
    ///   - tableChooser: asks the user which table holds a group's entries when the library has several
    ///     and nothing tells them apart; without it such a group links only what one table has.
    ///   - diceLookup: the library's dice, for the dice; no dice without it.
    ///   - inheritsGroup: see `CharacterSheetGrouping.group`.
    ///   - usesVocabulary: see `CharacterSheetGrouping.group`.
    ///   - isStatBlock: see `CharacterSheetGrouping.group`.
    @MainActor
    public static func result(
        from pairs: [CharacterSheetPair],
        template: CharacterTemplate? = nil,
        tableLookup: (any CharacterImportTableLookup)? = nil,
        tableChooser: CharacterTableChooser? = nil,
        diceLookup: (any CharacterImportDiceLookup)? = nil,
        inheritsGroup: Bool = true,
        usesVocabulary: Bool = true,
        isStatBlock: Bool = false
    ) async -> CharacterImportResult {
        let grouped = CharacterSheetGrouping.group(
            pairs, template: template, inheritsGroup: inheritsGroup, usesVocabulary: usesVocabulary, isStatBlock: isStatBlock
        )
        let ordered = CharacterSheetOrdering.ordered(grouped, template: template)
        var groups = CharacterSheetEntries.entries(of: ordered)
        if let tableLookup { await CharacterSheetLinks.apply(to: &groups, lookup: tableLookup, template: template, chooser: tableChooser) }
        CharacterSheetValueLinks.apply(to: &groups, template: template)
        var pendingDice: [CharacterImportResult.PendingDice] = []
        if let diceLookup { pendingDice = await CharacterSheetDice.apply(to: &groups, lookup: diceLookup) }
        return CharacterSheetEntries.result(from: groups, pendingDice: pendingDice)
    }
}

#endif
