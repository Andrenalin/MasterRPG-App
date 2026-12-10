// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing

@testable import CoreRPG

/// A sheet without a header (`showHeader: false`) still shows its inline rows in the viewer: in a
/// game the sheet is viewed, and a hidden header must not take the playback row with it.
@Suite("Sheet inline rows")
@MainActor
struct SheetInlineRowsTests {
    /// A headerless sheet with an audio's inline row.
    private func audioSheet(isFolded: Bool = false) -> SheetModel {
        let source = ItemRowModel(itemId: UUID(), typeId: .audio)
        let inline = SheetModel(source: source, type: .audio, name: "Rain", description: "", entries: [])
        return SheetModel(source: source, isFolded: isFolded, canAdd: false, showHeader: false, name: "Rain", description: "", inlineEntries: [inline], entries: [])
    }

    @Test("A headerless sheet shows its playback row in the viewer, without the header")
    func audioInViewer() {
        let sheet = audioSheet()
        #expect(sheet.showsInlineRows)
        #expect(!sheet.showsHeaderRows(isEditor: false))
        #expect(sheet.showsHeaderRows(isEditor: true))
    }

    @Test("A folded sheet or one without inline entries shows no inline rows")
    func noInlineRows() {
        #expect(!audioSheet(isFolded: true).showsInlineRows)
        let plain = SheetModel(source: ItemRowModel(itemId: UUID(), typeId: .adventure), name: "Plain", description: "", entries: [])
        #expect(!plain.showsInlineRows)
        #expect(plain.showsHeaderRows(isEditor: false))
    }
}
#endif
