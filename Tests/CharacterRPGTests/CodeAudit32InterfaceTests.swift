// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Foundation
import Testing

@testable import CharacterRPG

/// CODE_AUDIT_32 §8.14: the rows of the step editor's lists keep their identity when one above is deleted.
@MainActor
@Suite("Code audit 32 interface: step lists")
struct CodeAudit32StepListTests {
    @Test("Deleting a row moves the identities of those below up with their values")
    func identitiesFollowTheValues() {
        let rowIds = DraftRowIds()
        let before = rowIds.rows(count: 3).map(\.id)

        rowIds.remove(atOffsets: IndexSet(integer: 0))

        #expect(rowIds.rows(count: 2).map(\.id) == [before[1], before[2]])
        let added = rowIds.rows(count: 3).map(\.id)
        #expect(added[2] != before[0] && added[2] != before[2])
    }
}
#endif
