// @copyright André Trettin

import Foundation

public extension Bundle {
    /// The words of `code` ("de") in this bundle; `nil` when it has none for that language.
    /// `String(localized:locale:)` only formats, so words in another language than the app's are read from here.
    func languageBundle(forCode code: String) -> Bundle? {
        path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:))
    }
}
