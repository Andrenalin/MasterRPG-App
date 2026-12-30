// @copyright André Trettin

import Foundation

/// Keys for comparing text that differs only in how it is written. They are made without a locale, so every device gets
/// the same key.
public extension StringProtocol {
    /// Without case and accents: "Rüstung" and "rustung" have one key.
    var foldedKey: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// `foldedKey`, and full-width letters and digits are the usual ones.
    var widthFoldedKey: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
