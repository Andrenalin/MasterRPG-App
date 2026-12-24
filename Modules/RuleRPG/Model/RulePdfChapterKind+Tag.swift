// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG

extension RulePdfChapterKind {
    /// Whether `tags` mark a Rule as one of this kind. The tag editor writes tags in capitals, "New Rule from PDF" writes
    /// them as `tag` has them.
    func isTagged(in tags: [String]) -> Bool {
        tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }
}

#endif
