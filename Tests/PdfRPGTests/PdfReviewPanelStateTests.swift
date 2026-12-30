// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import Testing

@testable import PdfRPG

@Suite("Review panel of a PDF import")
struct PdfReviewPanelStateTests {
    @Test("A page hidden by editing comes back after the inspector was open in between")
    func editingThenInspector() {
        var state = PdfReviewPanelState()
        state.editingChanged(isEditing: true)
        state.toggleInspector()
        state.toggleInspector()
        #expect(!state.isPageShown, "still editing")

        state.editingChanged(isEditing: false)

        #expect(state.isPageShown)
        #expect(!state.isInspectorShown)
    }

    @Test("Editing that ends while the inspector is open keeps the page away until the inspector closes")
    func editingEndsUnderInspector() {
        var state = PdfReviewPanelState()
        state.editingChanged(isEditing: true)
        state.toggleInspector()
        state.editingChanged(isEditing: false)
        #expect(state.isInspectorShown && !state.isPageShown)

        state.toggleInspector()

        #expect(state.isPageShown)
    }

    @Test("A page the user hid stays hidden")
    func hiddenByUser() {
        var state = PdfReviewPanelState()
        state.togglePage()
        state.toggleInspector()
        state.toggleInspector()

        #expect(!state.isPageShown)
    }
}

#endif
