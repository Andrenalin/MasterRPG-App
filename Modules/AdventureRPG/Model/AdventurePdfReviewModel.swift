// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Observation

/// The review of one import: the items in the order of the steps (Photos, Maps, Characters, Tables, entries of the Adventure),
/// the one that is shown, and what the user typed for it.
@MainActor @Observable
final class AdventurePdfReviewModel {
    init(
        session: AdventurePdfReviewSession, controller: AdventurePdfReviewController,
        loadPage: @escaping @MainActor (Int) async -> PdfPageSnapshot?
    ) {
        adventureId = session.adventureId
        pdfId = session.pdfId
        name = session.name
        language = session.language
        templateId = session.templateId
        self.controller = controller
        self.loadPage = loadPage
        // Stable: the items of a step stay in the order of the text.
        items = AdventureReviewItem.Kind.allCases.flatMap { kind in session.items.filter { $0.kind == kind } }
        position = 0
        loadDraft()
    }

    let adventureId: UUID
    let pdfId: UUID
    let name: String
    /// The language the import described the items in, also used for what the review makes.
    let language: OutputLanguage?
    /// The reference Character the import read the stat blocks into, also used for a stat block the review makes.
    let templateId: UUID?
    private(set) var items: [AdventureReviewItem]
    /// Index of the shown item in `items`.
    private(set) var position: Int
    /// What the user types for the shown item; saved when the item is left (`commit`).
    var draftName = ""
    var draftDescription = ""
    /// The page shown next to the item.
    private(set) var snapshot: PdfPageSnapshot?
    /// The page of the item that `snapshot` is (1-based): the first one when the item is shown, another when the user chooses it.
    private(set) var shownPage: Int?
    /// Whether the page of the PDF is shown next to (or below) the editor. The toolbar button toggles it.
    private(set) var isPageShown = true
    /// Whether the inspector of the shown item (its links) is shown in the place of the page. Never together with the page.
    private(set) var isInspectorShown = false
    /// Whether the page was shown when the inspector took its place.
    private var isPageWasShownBeforeInspector = true
    /// The page was hidden by editing a header or an entry (not by the toolbar button), so it comes back when editing ends.
    private var isPageHiddenByEditing = false
    /// What went wrong with the last change, for an alert.
    var failure: String?
    /// The type a Photo is to be made (Character or Map) while the user chooses who gets it; `nil` when no choice is open.
    var assignmentTarget: AdventurePdfReviewController.Retype?
    /// A Character or Map is being made: the buttons wait.
    private(set) var isWorking = false
    private(set) var isFinished = false

    private let controller: AdventurePdfReviewController
    private let loadPage: @MainActor (Int) async -> PdfPageSnapshot?
    /// The pages rendered last, by page. A page is a picture of several MB, so only the last few are kept (the review of a
    /// book walks over hundreds of pages); `snapshotOrder` lists them, the one used last at the end.
    private var snapshots: [Int: PdfPageSnapshot] = [:]
    private var snapshotOrder: [Int] = []
    static let maximumCachedPages = 6
    /// The name and description the draft started with: only a changed draft is saved.
    private var savedName = ""
    private var savedDescription = ""

    // MARK: - Page visibility

    /// The toolbar button: shows or hides the page. A choice of the user stays until the user changes it.
    func togglePage() {
        isPageHiddenByEditing = false
        if isInspectorShown {
            // The inspector is in the place of the page: the button brings the page back.
            isInspectorShown = false
            isPageShown = true
        } else {
            isPageShown.toggle()
        }
    }

    /// The inspector toolbar button: the inspector of the shown item takes the place of the page, and the page comes back when
    /// the inspector is hidden again, unless the user hid it before.
    func toggleInspector() {
        isPageHiddenByEditing = false
        if isInspectorShown {
            hideInspector()
        } else {
            isPageWasShownBeforeInspector = isPageShown
            isPageShown = false
            isInspectorShown = true
        }
    }

    /// Hides the inspector and puts the page back as it was before the inspector.
    func hideInspector() {
        guard isInspectorShown else { return }
        isInspectorShown = false
        isPageShown = isPageWasShownBeforeInspector
    }

    /// A header or an entry of the item is edited (or no longer): on a compact screen the page makes room for the keyboard and
    /// the editor, and comes back when editing ends, unless the user hid it before.
    func editingChanged(isEditing: Bool) {
        if isEditing {
            guard isPageShown else { return }
            isPageShown = false
            isPageHiddenByEditing = true
        } else if isPageHiddenByEditing {
            isPageShown = true
            isPageHiddenByEditing = false
        }
    }

    // MARK: - Position

    var current: AdventureReviewItem? { items.indices.contains(position) ? items[position] : nil }

    /// The kinds that have items, in the order of the steps.
    var steps: [AdventureReviewItem.Kind] {
        AdventureReviewItem.Kind.allCases.filter { kind in items.contains { $0.kind == kind } }
    }

    /// "2 of 7": where the shown item is among those of its step.
    var stepPosition: (number: Int, count: Int)? {
        guard let current else { return nil }
        let sameKind = items.filter { $0.kind == current.kind }
        guard let number = sameKind.firstIndex(where: { $0.id == current.id }) else { return nil }
        return (number + 1, sameKind.count)
    }

    var canGoBack: Bool { position > 0 }
    var canGoForward: Bool { position < items.count - 1 }
    var isEmpty: Bool { items.isEmpty }

    /// The pages the shown item is on, in order: its first page and every page with a marked place of it (text goes on over
    /// several pages).
    var pages: [Int] {
        guard let current else { return [] }
        return Array(Set([current.page] + current.areas.map(\.page) + (highlightSource ?? []).map(\.page))).sorted()
    }

    /// The areas of the shown item on the shown page.
    var areasOnPage: [PdfPageArea] {
        guard let current, let shownPage else { return [] }
        return current.areas.filter { $0.page == shownPage }
    }

    // MARK: - The selected entry

    /// The entry the user selected in the editor next to the page: its place on the page is marked, apart from the places of
    /// the item.
    private(set) var selectedEntryId: UUID?

    /// The place of the entry that has one of its own: an entry of the Adventure (the text box it was made from) or a room of
    /// a Map (the section it was read from). `nil` for an entry without one, such as the entries of a Character or a Table.
    func ownAreas(ofEntry entryId: UUID) -> [PdfPageArea]? {
        if let item = items.first(where: { $0.kind == .entry && $0.entryId == entryId }), !item.areas.isEmpty {
            return item.areas
        }
        if let areas = current?.entryAreas[entryId], !areas.isEmpty {
            return areas
        }
        return nil
    }

    /// What is marked for the selected entry: its own place, or the places of the whole item when it has none.
    private var highlightSource: [PdfPageArea]? {
        guard let selectedEntryId, let current else { return nil }
        return ownAreas(ofEntry: selectedEntryId) ?? current.areas
    }

    /// The marked places of the selected entry on the shown page.
    var highlightedAreas: [PdfPageArea] {
        guard let shownPage else { return [] }
        return (highlightSource ?? []).filter { $0.page == shownPage }
    }

    /// The user selected an entry of the shown item in its editor, or none (`nil`). The page of its place is shown when the
    /// entry is on another page than the shown one.
    func selectEntry(_ entryId: UUID?) async {
        guard entryId != selectedEntryId else { return }
        selectedEntryId = entryId
        guard let source = highlightSource, !source.isEmpty, let shownPage, !source.contains(where: { $0.page == shownPage }),
              let page = source.map(\.page).min() else { return }
        await showPage(page)
    }

    func goForward() async {
        guard canGoForward else { return }
        commit()
        position += 1
        await show()
    }

    func goBack() async {
        guard canGoBack else { return }
        commit()
        position -= 1
        await show()
    }

    func go(to kind: AdventureReviewItem.Kind) async {
        guard let first = items.firstIndex(where: { $0.kind == kind }) else { return }
        commit()
        position = first
        await show()
    }

    /// Shows the item at `position`: its fields, its page.
    func show() async {
        loadDraft()
        selectedEntryId = nil
        shownPage = current?.page
        await loadShownPage()
    }

    /// Shows another page of the shown item, with the places of the item on it.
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
        if let cached = snapshots[page] {
            remember(cached, ofPage: page)
            snapshot = cached
            return
        }
        snapshot = nil
        let loaded = await loadPage(page)
        // The user may have gone on while the page rendered.
        guard shownPage == page else { return }
        if let loaded { remember(loaded, ofPage: page) }
        snapshot = loaded
    }

    /// Keeps `snapshot` as the one used last, and lets go of the oldest ones beyond `maximumCachedPages`.
    private func remember(_ snapshot: PdfPageSnapshot, ofPage page: Int) {
        snapshots[page] = snapshot
        snapshotOrder.removeAll { $0 == page }
        snapshotOrder.append(page)
        while snapshotOrder.count > Self.maximumCachedPages {
            snapshots[snapshotOrder.removeFirst()] = nil
        }
    }

    /// How many pages are kept; for the tests.
    var cachedPageCount: Int { snapshots.count }

    // MARK: - Change

    /// Saves what the user typed for the shown item.
    func commit() {
        guard let current, draftName != savedName || draftDescription != savedDescription else { return }
        let changed = controller.change(current, name: draftName, description: draftDescription, adventureId: adventureId)
        items[position] = changed
        savedName = draftName
        savedDescription = draftDescription
    }

    /// Deletes the shown item (and its link in the Adventure) and shows the next one.
    func deleteCurrent() async {
        guard let current else { return }
        await controller.delete(current, adventureId: adventureId)
        items.remove(at: position)
        position = min(position, max(0, items.count - 1))
        await show()
    }

    // MARK: - Keep or remove

    /// The review ids of the items that are marked to be removed. Nothing is deleted before `removeMarked`.
    private(set) var removedIds: Set<UUID> = []

    func isRemoved(_ item: AdventureReviewItem) -> Bool {
        removedIds.contains(item.id)
    }

    /// Marks the item to be removed when the review is done, or keeps it.
    func setRemoved(_ isRemoved: Bool, for item: AdventureReviewItem) {
        if isRemoved {
            removedIds.insert(item.id)
        } else {
            removedIds.remove(item.id)
        }
    }

    func toggleRemoved(_ item: AdventureReviewItem) {
        setRemoved(!isRemoved(item), for: item)
    }

    var removedCount: Int { items.filter { removedIds.contains($0.id) }.count }

    /// The items of the list, by step in the order of the steps.
    var groups: [(kind: AdventureReviewItem.Kind, items: [AdventureReviewItem])] {
        steps.map { kind in (kind, items.filter { $0.kind == kind }) }
    }

    /// Deletes the items marked to be removed, with their links in the Adventure; the text of the PDF they were made from
    /// goes back into the Adventure.
    func removeMarked() async {
        guard !isWorking else { return }
        commit()
        isWorking = true
        defer { isWorking = false }
        for item in items where removedIds.contains(item.id) {
            await controller.delete(item, adventureId: adventureId)
        }
        items.removeAll { removedIds.contains($0.id) }
        removedIds = []
        position = min(position, max(0, items.count - 1))
    }

    /// The cleaner of Done: links to items that are gone leave the Adventure, links of renamed items get the new name, and the
    /// modules repair the links of what is left. Call it after `removeMarked`.
    @discardableResult
    func cleanLinks() async -> AdventurePdfReviewController.CleanReport {
        isWorking = true
        defer { isWorking = false }
        commit()
        return controller.cleanLinks(adventureId: adventureId, items: items)
    }

    /// Deletes everything the import made: the Adventure, its Photos, Maps, Characters and Tables, and the folders that held
    /// them.
    func discardAll() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        await controller.discard(items, adventureId: adventureId, pdfName: name)
        items = []
        removedIds = []
        position = 0
    }

    // MARK: - Select

    /// Makes the item the shown one, without loading its page: for a change from the list.
    func focus(_ item: AdventureReviewItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }), index != position else { return }
        commit()
        position = index
        loadDraft()
        shownPage = current?.page
    }

    /// Shows the item with the id: its fields and its page, for the screen of one item.
    func select(_ itemId: UUID) async {
        guard let index = items.firstIndex(where: { $0.id == itemId }) else { return }
        commit()
        position = index
        await show()
    }

    /// The types the shown item can be made into.
    var retypes: [AdventurePdfReviewController.Retype] {
        current.map { retypes(of: $0) } ?? []
    }

    func retypes(of item: AdventureReviewItem) -> [AdventurePdfReviewController.Retype] {
        AdventurePdfReviewController.retypes(of: item.kind)
    }

    /// The segments of the type control of the item's row.
    func typeChoices(of item: AdventureReviewItem) -> [AdventurePdfReviewController.Retype] {
        AdventurePdfReviewController.choices(of: item.kind)
    }

    /// The segment that is on: the type the item has now.
    func type(of item: AdventureReviewItem) -> AdventurePdfReviewController.Retype {
        AdventurePdfReviewController.type(of: item.kind)
    }

    /// The choice of a segment. The one that is on does nothing; a Photo made a Character or Map asks who gets it first
    /// (`assignmentTarget`); every other change is made at once, and `failure` tells why it could not be.
    func choose(_ target: AdventurePdfReviewController.Retype, for item: AdventureReviewItem) async {
        guard target != type(of: item), typeChoices(of: item).contains(target) else { return }
        // The text of the Adventure goes to a Map, Table or Character that is asked for: an existing one or, for a Table and
        // Character, a new one.
        if item.kind == .photo, target == .character || target == .map {
            focus(item)
            assignmentTarget = target
        } else if item.kind == .entry, target == .map || target == .table || target == .character {
            focus(item)
            assignmentTarget = target
        } else {
            await retype(item, to: target)
        }
    }

    /// Makes the item an item of another type; the change is told by `failure` when it cannot be made.
    func retype(_ item: AdventureReviewItem, to target: AdventurePdfReviewController.Retype) async {
        focus(item)
        await retypeCurrent(to: target)
    }

    /// Makes the shown item an item of another type. When that works the new item is shown; when it does not, `failure` says why.
    func retypeCurrent(to target: AdventurePdfReviewController.Retype) async {
        guard let current, !isWorking else { return }
        commit()
        // The new item is described by the model, which takes a while.
        isWorking = true
        defer { isWorking = false }
        let outcome = await controller.retype(
            self.current ?? current, to: target, adventureId: adventureId, pdfId: pdfId, language: language, templateId: templateId,
            pdfName: name, items: items
        )
        guard apply(outcome) else { return }
        await show()
    }

    /// The Characters or Maps the shown Photo can be given to: the ones of the import that have no Photo and are not marked
    /// to be removed.
    func owners(for target: AdventurePdfReviewController.Retype) -> [AdventureReviewItem] {
        AdventurePdfReviewController.owners(for: target, in: items.filter { !removedIds.contains($0.id) })
    }

    /// The Maps, Tables or Characters the shown text of the Adventure can be added to: the ones of the import that are not marked
    /// to be removed.
    func textTargets(for target: AdventurePdfReviewController.Retype) -> [AdventureReviewItem] {
        AdventurePdfReviewController.textTargets(for: target, in: items.filter { !removedIds.contains($0.id) })
    }

    /// Puts the shown text of the Adventure into a Map, Table or Character: as a new entry of an existing one, or in a new Table
    /// or Character read from the text. The sheet that asked closes; `failure` says why it did not work.
    func addCurrentText(as target: AdventurePdfReviewController.Retype, to destination: AdventurePdfReviewController.TextDestination) async {
        guard let current, current.kind == .entry, !isWorking else { return }
        commit()
        isWorking = true
        defer { isWorking = false }
        let entry = self.current ?? current
        let outcome: AdventurePdfReviewController.RetypeOutcome
        switch destination {
        case .existing(let reviewId):
            guard let existing = items.first(where: { $0.id == reviewId }) else {
                assignmentTarget = nil
                return
            }
            outcome = controller.appendText(of: entry, to: existing, adventureId: adventureId)
        case .new:
            outcome = await controller.retype(
                entry, to: target, adventureId: adventureId, pdfId: pdfId, language: language, templateId: templateId, pdfName: name,
                items: items
            )
        }
        assignmentTarget = nil
        guard apply(outcome) else { return }
        await show()
    }

    /// Gives the shown Photo to a Character or Map (an existing one without a Photo, or a new one made from the Photo and the
    /// text boxes next to it) and shows the result, to be checked in the step of the Characters or Maps. `failure` says why not.
    /// - Parameter rooms: for a Map, the review ids of the text of the Adventure that becomes rooms of it (new entries of the Map;
    ///   the entry of the Adventure keeps a link to the Map instead of the text).
    func assignCurrentPhoto(
        as target: AdventurePdfReviewController.Retype, to owner: AdventurePdfReviewController.PhotoOwner, rooms: [UUID] = []
    ) async {
        guard let current, !isWorking else { return }
        commit()
        isWorking = true
        defer { isWorking = false }
        var outcome = await controller.assign(
            self.current ?? current, as: target, to: owner, items: items, adventureId: adventureId, pdfName: name,
            language: language, templateId: templateId
        )
        if target == .map { outcome = addingRooms(rooms, to: outcome) }
        guard apply(outcome) else { return }
        assignmentTarget = nil
        await show()
    }

    /// The text of the Adventure a Map made from the shown Photo can take as its rooms (`roomTexts(for:in:)`), without the items
    /// marked to be removed.
    var roomTexts: (next: [AdventureReviewItem], others: [AdventureReviewItem]) {
        guard let current else { return ([], []) }
        return AdventurePdfReviewController.roomTexts(for: current, in: items.filter { !removedIds.contains($0.id) })
    }

    /// The Map `outcome` made or gave a Photo to, with the text of the entries `rooms` added as its rooms.
    private func addingRooms(_ rooms: [UUID], to outcome: AdventurePdfReviewController.RetypeOutcome) -> AdventurePdfReviewController.RetypeOutcome {
        guard !rooms.isEmpty else { return outcome }
        func filled(_ map: AdventureReviewItem) -> AdventureReviewItem {
            var map = map
            for reviewId in rooms {
                guard let entry = items.first(where: { $0.id == reviewId }),
                      case .assigned(let updated) = controller.appendText(of: entry, to: map, adventureId: adventureId) else { continue }
                map = updated
            }
            return map
        }
        switch outcome {
        case .replaced(let made) where made.count == 1 && made[0].kind == .map:
            return .replaced([filled(made[0])])
        case .assigned(let existing) where existing.kind == .map:
            return .assigned(filled(existing))
        default:
            return outcome
        }
    }

    /// Puts what a change gave in place of the shown item. `false` when it failed, which `failure` tells.
    ///
    /// A Photo that became a Character or Map is handled like a Photo that was kept: the review stays where it is and goes on
    /// with the item that followed the Photo. The new Character or Map is checked in its own step.
    private func apply(_ outcome: AdventurePdfReviewController.RetypeOutcome) -> Bool {
        let nextId = current?.kind == .photo && items.indices.contains(position + 1) ? items[position + 1].id : nil
        switch outcome {
        case .removed:
            items.remove(at: position)
            position = min(position, max(0, items.count - 1))
        case .replaced(let replacements):
            items.remove(at: position)
            items = AdventureReviewItem.Kind.allCases.flatMap { kind in
                (items + replacements).filter { $0.kind == kind }
            }
            position = items.firstIndex { $0.id == nextId } ?? items.firstIndex { item in replacements.contains { $0.id == item.id } }
                ?? min(position, max(0, items.count - 1))
        case .assigned(let updated):
            items.remove(at: position)
            if let index = items.firstIndex(where: { $0.id == updated.id }) {
                items[index] = updated
                position = items.firstIndex { $0.id == nextId } ?? index
            } else {
                position = min(position, max(0, items.count - 1))
            }
        case .failed(let message):
            failure = message
            return false
        }
        return true
    }

    // MARK: - The item in its module

    /// The name of the shown item as it is now: the editor of its module may have renamed it.
    var shownName: String {
        current.map { name(of: $0) } ?? ""
    }

    /// The name of the item as it is now: the editor of its module may have renamed it.
    func name(of item: AdventureReviewItem) -> String {
        controller.fields(of: item, adventureId: adventureId)?.name ?? item.name
    }

    /// The description of the item as it is now, or the text of an entry.
    func description(of item: AdventureReviewItem) -> String {
        controller.fields(of: item, adventureId: adventureId)?.description ?? ""
    }

    /// The id of what the shown item is in its module, for the editor of the module in the review: the Photo, Map, Character
    /// or Table, or the Adventure for one of its entries.
    var viewedItemId: UUID? {
        switch current?.kind {
        case .photo?, .map?, .character?, .table?: current?.itemId
        case .entry?: adventureId
        case nil: nil
        }
    }

    func finish() {
        commit()
        isFinished = true
    }

    private func loadDraft() {
        guard let current, let fields = controller.fields(of: current, adventureId: adventureId) else {
            draftName = ""
            draftDescription = ""
            savedName = ""
            savedDescription = ""
            return
        }
        draftName = fields.name
        draftDescription = fields.description
        savedName = fields.name
        savedDescription = fields.description
    }
}

#endif
