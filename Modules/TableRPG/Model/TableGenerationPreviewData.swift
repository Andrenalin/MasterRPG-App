// @copyright André Trettin

import CoreRPG
import Foundation

// MARK: Table Generation Preview Fixtures

extension TableGenerationController {
    @MainActor static var preview: TableGenerationController {
        TableRootModel.preview.generationController
    }
}

extension TableGenerationSessionStore {
    @MainActor static var preview: TableGenerationSessionStore {
        TableRootModel.preview.generationSessionStore
    }
}

extension TableGenerationModel {
    /// A dice table ("Beutetabelle B") with nothing chosen yet.
    @MainActor static var preview: TableGenerationModel {
        TableGenerationController.preview.makeModel(itemId: TableModel.previewId)
    }

    /// The same dice table with its first entry already resolved, so
    /// previews can show a "selected"/confirmable state.
    @MainActor static var previewResolved: TableGenerationModel {
        let controller = TableGenerationController.preview
        let model = controller.makeModel(itemId: TableModel.previewId)
        if let entry = model.root.entries.first {
            controller.select(entryId: entry.id, in: model.root, model: model)
        }
        return model
    }

    /// The dice table with a roll applied, so previews can show the
    /// "Rolled N" state (`select` alone clears `lastRoll`, so this needs
    /// `apply`/`roll` instead of `previewResolved`).
    @MainActor static var previewRolled: TableGenerationModel {
        let controller = TableGenerationController.preview
        let model = controller.makeModel(itemId: TableModel.previewId)
        controller.apply(result: 1, to: model.root, model: model)
        return model
    }

    /// A multi-select "list" table ("Roadside Encounters") with nothing
    /// chosen yet.
    @MainActor static var previewList: TableGenerationModel {
        TableGenerationController.preview.makeModel(itemId: TableModel.previewShortListId)
    }

    /// The list table with its linked entry selected, producing a nested
    /// child occurrence directly underneath that entry.
    @MainActor static var previewNested: TableGenerationModel {
        let controller = TableGenerationController.preview
        let model = controller.makeModel(itemId: TableModel.previewShortListId)
        if let linkedEntry = model.root.entries.last {
            controller.select(entryId: linkedEntry.id, in: model.root, model: model)
        }
        return model
    }

    /// The list table with every entry explicitly decided (selected or
    /// hidden), including the nested table spawned by the linked entry —
    /// the state where the outcome preview becomes an editable field.
    @MainActor static var previewFullyDecided: TableGenerationModel {
        let controller = TableGenerationController.preview
        let model = controller.makeModel(itemId: TableModel.previewShortListId)
        let entries = model.root.entries

        if let first = entries.first {
            controller.select(entryId: first.id, in: model.root, model: model)
        }
        for entry in entries.dropFirst().dropLast() {
            controller.hide(entryId: entry.id, in: model.root, model: model)
        }
        if let linked = entries.last {
            controller.select(entryId: linked.id, in: model.root, model: model)
            if let child = model.root.children.first(where: { $0.sourceEntryId == linked.id }),
               let childEntry = child.entries.first {
                controller.select(entryId: childEntry.id, in: child, model: model)
            }
        }
        return model
    }

    /// The fully decided list table with a written name and detail groups, as Apple Intelligence
    /// writes them.
    @MainActor static var previewReadable: TableGenerationModel {
        let model = previewFullyDecided
        if let key = model.readableOutcomeKey {
            model.readableOutcomeRecord = TableGenerationReadableOutcomeRecord(
                key: key,
                outcome: TableReadableOutcome(name: "Wandering Merchant", groups: [
                    TableReadableOutcome.Group(name: "Sells", content: "rope, lamp oil"),
                    TableReadableOutcome.Group(name: "Mood", content: "cheerful")
                ])
            )
        }
        return model
    }

    /// A table with no entries, producing the empty-state error message.
    @MainActor static var previewEmpty: TableGenerationModel {
        TableGenerationController.preview.makeModel(itemId: TableModel.previewEmptyId)
    }
}
