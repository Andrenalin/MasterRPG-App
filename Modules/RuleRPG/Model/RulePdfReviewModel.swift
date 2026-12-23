// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Observation
import PdfRPG

/// The review of one import: the Rules and Tables, the one that is shown, its page, and what is to be removed.
@MainActor @Observable
final class RulePdfReviewModel {
    init(
        session: RulePdfReviewSession, controller: RulePdfReviewController,
        loadPage: @escaping @MainActor (Int) async -> PdfPageSnapshot?
    ) {
        pdfId = session.pdfId
        name = session.name
        reuse = session.reuse
        var controller = controller
        controller.reuse = session.reuse
        self.controller = controller
        self.loadPage = loadPage
        // Stable: the items of a kind stay in the order they were made.
        items = RuleReviewItem.Kind.allCases.flatMap { kind in session.items.filter { $0.kind == kind } }
    }

    let pdfId: UUID
    let name: String
    /// What the import took from the library instead of making it; the rows say so.
    let reuse: ImportReuse
    private(set) var items: [RuleReviewItem]
    /// Index of the shown item in `items`.
    private(set) var position = 0
    /// The page shown next to the item.
    private(set) var snapshot: PdfPageSnapshot?
    /// The page of the item that `snapshot` is (1-based).
    private(set) var shownPage: Int?
    /// The entry the user selected in the editor next to the page: its place on the page is marked.
    private(set) var selectedEntryId: UUID?
    /// The review ids of the items that are marked to be removed. Nothing is deleted before `removeMarked`.
    private(set) var removedIds: Set<UUID> = []
    /// Items are being deleted: the buttons wait.
    private(set) var isWorking = false

    private let controller: RulePdfReviewController
    private let loadPage: @MainActor (Int) async -> PdfPageSnapshot?
    private var snapshots = PdfPageCache()

    // MARK: - Page visibility

    /// Whether the page or the inspector is shown next to the editor.
    private var panel = PdfReviewPanelState()
    var isPageShown: Bool { panel.isPageShown }
    var isInspectorShown: Bool { panel.isInspectorShown }
    func togglePage() { panel.togglePage() }
    func toggleInspector() { panel.toggleInspector() }
    func hideInspector() { panel.hideInspector() }
    func editingChanged(isEditing: Bool) { panel.editingChanged(isEditing: isEditing) }

    // MARK: - The shown item

    var current: RuleReviewItem? { items.indices.contains(position) ? items[position] : nil }
    var isEmpty: Bool { items.isEmpty }

    /// The pages the shown item is on, in order.
    var pages: [Int] {
        guard let current else { return [] }
        return Array(Set([current.page] + current.areas.map(\.page))).sorted()
    }

    /// The areas of the shown item on the shown page.
    var areasOnPage: [PdfPageArea] {
        guard let current, let shownPage else { return [] }
        return current.areas.filter { $0.page == shownPage }
    }

    /// The places of the selected step on the shown page.
    var highlightedAreas: [PdfPageArea] {
        guard let shownPage, let selectedEntryId else { return [] }
        return (current?.entryAreas[selectedEntryId] ?? []).filter { $0.page == shownPage }
    }

    /// The user selected an entry of the shown item in its editor, or none. The page of its place is shown when the entry is
    /// on another page than the shown one.
    func selectEntry(_ entryId: UUID?) async {
        guard entryId != selectedEntryId else { return }
        selectedEntryId = entryId
        guard let entryId, let source = current?.entryAreas[entryId], let shownPage,
              !source.contains(where: { $0.page == shownPage }), let page = source.map(\.page).min() else { return }
        await showPage(page)
    }

    /// Shows the item with the review id: its page, for the screen of one item.
    func select(_ id: UUID) async {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        position = index
        selectedEntryId = nil
        shownPage = current?.page
        await loadShownPage()
    }

    /// Shows another page of the shown item.
    func showPage(_ page: Int) async {
        guard pages.contains(page), page != shownPage else { return }
        shownPage = page
        await loadShownPage()
    }

    private func loadShownPage() async {
        guard let page = shownPage else {
            snapshot = nil
            return
        }
        if let cached = snapshots.snapshot(ofPage: page) {
            snapshots.remember(cached, ofPage: page)
            snapshot = cached
            return
        }
        snapshot = nil
        let loaded = await loadPage(page)
        // The user may have gone on while the page rendered.
        guard shownPage == page else { return }
        if let loaded { snapshots.remember(loaded, ofPage: page) }
        snapshot = loaded
    }

    /// The name of the item as it is now: the editor of its module may have renamed it.
    func name(of item: RuleReviewItem) -> String {
        controller.name(of: item) ?? item.name
    }

    // MARK: - Keep or remove

    func isRemoved(_ item: RuleReviewItem) -> Bool {
        removedIds.contains(item.id)
    }

    /// Marks the item to be removed when the review is done, or keeps it.
    func setRemoved(_ isRemoved: Bool, for item: RuleReviewItem) {
        if isRemoved {
            removedIds.insert(item.id)
        } else {
            removedIds.remove(item.id)
        }
    }

    /// The items of the list, by kind.
    var groups: [(kind: RuleReviewItem.Kind, items: [RuleReviewItem])] {
        RuleReviewItem.Kind.allCases.compactMap { kind in
            let found = items.filter { $0.kind == kind }
            return found.isEmpty ? nil : (kind, found)
        }
    }

    /// Deletes the items marked to be removed; the links of the Rules to a removed Table are taken out.
    func removeMarked() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let removed = items.filter { removedIds.contains($0.id) }
        let kept = items.filter { !removedIds.contains($0.id) }
        controller.removeLinks(to: removed, from: kept)
        await controller.delete(removed, pdfName: name)
        items = kept
        removedIds = []
        position = min(position, max(0, items.count - 1))
    }

    /// The links of the Rules follow the Tables the user renamed or deleted in the review.
    func cleanLinks() {
        items = controller.cleanLinks(items: items)
    }

    /// Deletes everything the import made, and the folders that held it.
    func discardAll() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        await controller.delete(items, pdfName: name)
        items = []
        removedIds = []
        position = 0
    }
}

#endif
