// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Puts the values of a stat block in their places, with the code "New Character from PDF" uses (`CharacterSheetImport`).
///
/// With a reference Character a label is matched to one of its entries by name (without case and accents), the entry goes into
/// that entry's group and place, and the table links, dice and value links apply. An entry the reference does not have stays an
/// entry of the Character itself, in the order of the stat block, so no value of the stat block is lost.
///
/// Without one the values go into the groups a sheet's have (attributes, battle values, weapons …), read with the words of stat
/// blocks. A label that says nothing, such as an ability, stays an entry of the Character itself. The label keeps its spelling.
public enum AdventureStatBlockTemplate {
    /// `creature`'s entries, put into `template`'s structure, or grouped without one.
    @MainActor
    public static func result(
        for creature: AdventureCharacter, template: CharacterTemplate?,
        tableLookup: (any CharacterImportTableLookup)? = nil, diceLookup: (any CharacterImportDiceLookup)? = nil
    ) async -> CharacterImportResult {
        let pairs = creature.result.sections.flatMap(\.entries).map {
            CharacterSheetPair(label: $0.name, value: $0.value, page: creature.page)
        }
        // A stat block's abilities follow its numbers, they do not belong to the last of them. With a reference its words
        // alone sort the values.
        return await CharacterSheetImport.result(
            from: pairs, template: template, tableLookup: tableLookup, diceLookup: diceLookup, inheritsGroup: false,
            usesVocabulary: template == nil, isStatBlock: template == nil
        )
    }
}

#endif
