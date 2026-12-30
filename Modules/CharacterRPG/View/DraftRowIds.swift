// @copyright André Trettin

import Foundation

/// The identities of the rows of a list whose values have none of their own. A row keeps its identity, and with it the
/// focus and the swipe, when a row above it is deleted; identified by position, the next value took them over.
@MainActor
final class DraftRowIds {
    struct Row: Identifiable, Equatable {
        let id: UUID
        let index: Int
    }

    private var ids: [UUID] = []

    /// A row for each of `count` values; rows added at the end get new identities.
    func rows(count: Int) -> [Row] {
        while ids.count < count { ids.append(UUID()) }
        return (0..<count).map { Row(id: ids[$0], index: $0) }
    }

    /// Call it together with the removal of the values.
    func remove(atOffsets offsets: IndexSet) {
        ids = ids.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
    }
}
