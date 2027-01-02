// @copyright André Trettin

import Foundation

/// The level of a Character as a value a formula can name. A Character has no entry for it: a link to `entryId` of a
/// Character reads its level.
public enum CharacterLevelLink {
    public static let entryId = UUID(uuidString: "00000000-0000-4000-8000-00004C45564C")!

    /// The names a Rule gives the level, in lower case.
    public static let names = ["level", "stufe", "เลเวล"]

    public static func isName(_ name: String) -> Bool {
        names.contains(name.withoutLink().trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}
