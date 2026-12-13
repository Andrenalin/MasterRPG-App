// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Reads a stat block into the structure of a reference Character, with the code "New Character from PDF" uses
/// (`CharacterSheetImport`): a label is matched to an entry of the reference by its name (without case and accents), the entry
/// goes into that entry's group and place, and the table links, dice and value links apply. The label keeps its spelling, as
/// on a sheet. An entry the reference does not have stays an entry of the Character itself, so no value of the stat block is
/// lost.
public enum AdventureStatBlockTemplate {
    /// `creature`'s entries, put into `template`'s structure.
    @MainActor
    public static func result(
        for creature: AdventureCharacter, template: CharacterTemplate,
        tableLookup: (any CharacterImportTableLookup)? = nil, diceLookup: (any CharacterImportDiceLookup)? = nil
    ) async -> CharacterImportResult {
        let pairs = creature.result.sections.flatMap(\.entries).map {
            CharacterSheetPair(label: $0.name, value: $0.value, page: creature.page)
        }
        // A stat block's abilities follow its numbers, they do not belong to the last of them: a label the reference and the
        // common words do not know stays an entry of the Character itself.
        return await CharacterSheetImport.result(
            from: pairs, template: template, tableLookup: tableLookup, diceLookup: diceLookup, inheritsGroup: false
        )
    }
}

#endif
