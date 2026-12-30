// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing

@testable import CoreRPG

/// CODE_AUDIT_32 §7.6: the environment value is set on every pass of the view around a sheet.
@MainActor
@Suite("Sheet entry note action")
struct SheetEntryNoteActionTests {
    @Test("Two actions for one item are equal, whatever their handlers")
    func equalByItem() {
        let itemId = UUID()
        #expect(SheetEntryNoteAction(itemId: itemId) { _ in } == SheetEntryNoteAction(itemId: itemId) { _ in })
        #expect(SheetEntryNoteAction(itemId: itemId) { _ in } != SheetEntryNoteAction(itemId: UUID()) { _ in })
    }
}
#endif
