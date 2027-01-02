// @copyright André Trettin

import Foundation

/// What a list of a rulebook holds. Outside the generator, which tvOS has not: the Foundry VTT import reads it too.
public enum CharacterRuleListKind: String, Sendable, CaseIterable {
    case talents, spells, weapons, armor, other

    /// The kind of a list or sheet table by its name.
    public init(listName: String) {
        let name = listName.lowercased()
        // Classes, schools and hero classes are chosen once and are no list of things to have.
        self = if ["klasse", "class", "schule", "school"].contains(where: name.contains) {
            .other
        } else if ["talent", "feat", "vorteil"].contains(where: name.contains) {
            .talents
        } else if ["zauber", "spell", "spruch", "sprüche", "คาถา"].contains(where: name.contains) {
            .spells
        } else if ["waffe", "weapon", "อาวุธ"].contains(where: name.contains) {
            .weapons
        } else if ["rüstung", "ruestung", "armor", "armour", "เกราะ"].contains(where: name.contains) {
            .armor
        } else {
            .other
        }
    }
}
