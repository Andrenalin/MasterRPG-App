// @copyright André Trettin

import Foundation

/// The tags a Core Data row stores, read for Spotlight. Rows store a CRDT register of a tag
/// array; the Spotlight indexers decoded it as a register of a string, which never matches, so
/// every item was indexed without keywords. A legacy comma list is still read.
/// See CODE_AUDIT_30 §5.18.
public enum StoredTags {
    public static func keywords(_ stored: String?) -> [String]? {
        let stored = stored ?? ""
        let tags: [String]
        if let register = CRDT<[String]>(validating: stored) {
            tags = register.wrappedValue
        } else if let legacyRegister = CRDT<String>(validating: stored) {
            tags = commaList(legacyRegister.wrappedValue)
        } else if !stored.hasPrefix("{") {
            tags = commaList(stored)
        } else {
            tags = []
        }
        let keywords = tags.filter { !$0.isEmpty }
        return keywords.isEmpty ? nil : keywords
    }

    private static func commaList(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
