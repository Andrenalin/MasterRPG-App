// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG

/// Whether the review of an import shows the page of the PDF or the inspector next to the editor of an item. Never both.
public struct PdfReviewPanelState: Equatable, Sendable {
    public init() {}

    /// Whether the page of the PDF is shown next to (or below) the editor. The toolbar button toggles it.
    public private(set) var isPageShown = true
    /// Whether the inspector of the shown item (its links) is shown in the place of the page.
    public private(set) var isInspectorShown = false
    /// Whether the page was shown when the inspector took its place.
    private var isPageWasShownBeforeInspector = true
    /// The page was hidden by editing a header or an entry (not by the toolbar button), so it comes back when editing ends.
    private var isPageHiddenByEditing = false

    /// The toolbar button: shows or hides the page. A choice of the user stays until the user changes it.
    public mutating func togglePage() {
        isPageHiddenByEditing = false
        if isInspectorShown {
            // The inspector is in the place of the page: the button brings the page back.
            isInspectorShown = false
            isPageShown = true
        } else {
            isPageShown.toggle()
        }
    }

    /// The inspector toolbar button: the inspector takes the place of the page, and the page comes back when the inspector is
    /// hidden again, unless the user hid it before.
    public mutating func toggleInspector() {
        if isInspectorShown {
            hideInspector()
        } else {
            // A page hidden only while editing counts as shown: it comes back after the inspector or the editing.
            isPageWasShownBeforeInspector = isPageShown || isPageHiddenByEditing
            isPageShown = false
            isInspectorShown = true
        }
    }

    /// Hides the inspector and puts the page back as it was before the inspector. While an entry is edited the page stays
    /// away until editing ends.
    public mutating func hideInspector() {
        guard isInspectorShown else { return }
        isInspectorShown = false
        isPageShown = isPageWasShownBeforeInspector && !isPageHiddenByEditing
    }

    /// A header or an entry of the item is edited (or no longer): on a compact screen the page makes room for the keyboard and
    /// the editor, and comes back when editing ends, unless the user hid it before.
    public mutating func editingChanged(isEditing: Bool) {
        if isEditing {
            guard isPageShown else { return }
            isPageShown = false
            isPageHiddenByEditing = true
        } else if isPageHiddenByEditing {
            isPageHiddenByEditing = false
            // With the inspector open the page comes back when that closes.
            if !isInspectorShown { isPageShown = true }
        }
    }
}

/// The pages of a review rendered last, by page. A page is a picture of several MB, so only the last few are kept (the review
/// of a book walks over hundreds of pages).
public struct PdfPageCache: Sendable {
    public init() {}

    public static let maximumPages = 6

    private var snapshots: [Int: PdfPageSnapshot] = [:]
    /// The pages, the one used last at the end.
    private var order: [Int] = []

    public var count: Int { snapshots.count }

    public func snapshot(ofPage page: Int) -> PdfPageSnapshot? { snapshots[page] }

    /// Keeps `snapshot` as the one used last, and lets go of the oldest ones beyond `maximumPages`.
    public mutating func remember(_ snapshot: PdfPageSnapshot, ofPage page: Int) {
        snapshots[page] = snapshot
        order.removeAll { $0 == page }
        order.append(page)
        while order.count > Self.maximumPages {
            snapshots[order.removeFirst()] = nil
        }
    }
}

#endif
