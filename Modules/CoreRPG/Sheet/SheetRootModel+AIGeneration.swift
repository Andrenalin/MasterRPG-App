// @copyright André Trettin

import SwiftUI

extension SheetRootModel {
    // MARK: - AI generation

    public func updateAIPreview(_ entry: SheetModel?) {
        let wasNil = sheetModel.aiPreviewEntry == nil
        sheetModel.aiPreviewEntry = entry
        if wasNil, let entry {
            setScrollEntryId(source: entry.source, entryId: entry.source.itemId)
        }
    }

    public func updateAIGenerated(_ entries: [SheetModel]) {
        let previousCount = sheetModel.aiGeneratedEntries.count
        sheetModel.aiGeneratedEntries = entries
        if entries.count > previousCount, let last = entries.last {
            setScrollEntryId(source: last.source, entryId: last.source.itemId)
        }
    }

    public func clearAIState() {
        sheetModel.aiPreviewEntry = nil
        sheetModel.aiGeneratedEntries = []
        sheetModel.aiDraftSlots = []
    }

    /// Starts the drafts of a new extraction; its first merge replaces the drafts shown so far.
    public func beginAIDrafts() {
        sheetModel.aiDraftSlots = []
    }

    /// Merges an extraction snapshot into the drafts by position. A draft still shown keeps its
    /// instance (and takes the snapshot's text); a position the user took over or deleted stays
    /// out. The extraction wrote its own array back on every entry and new instances at the end:
    /// a draft taken over during the stream came back, and a second Take Over saved it twice.
    /// See CODE_AUDIT_31 §5.29.
    public func mergeAIGenerated(_ snapshot: [SheetModel]) {
        var slots = sheetModel.aiDraftSlots
        for (index, entry) in snapshot.enumerated() {
            guard index < slots.count else {
                slots.append(entry)
                continue
            }
            guard let shown = slots[index] else { continue }
            if shown.name != entry.name { shown.name = entry.name }
            if shown.description != entry.description { shown.description = entry.description }
        }
        sheetModel.aiDraftSlots = slots
        updateAIGenerated(slots.compactMap { $0 })
    }

    /// The user took `entry` over or deleted it.
    func retireAIDraft(_ entry: SheetModel) {
        sheetModel.aiGeneratedEntries.removeAll { $0 === entry }
        guard let index = sheetModel.aiDraftSlots.firstIndex(where: { $0 === entry }) else { return }
        sheetModel.aiDraftSlots[index] = nil
    }

    public func setAIModeActive(_ isActive: Bool) {
        guard isAIModeActive != isActive else { return }
        isAIModeActive = isActive
    }

    func commitAIEntry(_ entry: SheetModel, parent: SheetModel) {
        _ = entryDataEditable(for: parent.source)?.insertEntry(
            itemId: parent.source.itemId,
            name: entry.name,
            content: entry.description,
            position: .end,
            forceSave: persistsEdits
        )
        retireAIDraft(entry)
        updateParent(parent)
        MasterRPGTips.recordGeneratedContentAccepted()
    }
}
