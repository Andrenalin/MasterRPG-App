// @copyright André Trettin

#if !os(tvOS)

import AppIntents
import CoreRPG
import Foundation

/// A row of a random table that Siri writes from what the game master said ("a forest encounter
/// table: wolves, a lost traveler, nothing"). It is a value, not an item of the library: only
/// `CreateRandomTableIntent` turns it into a row.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppEntity(.generable)
struct TableRowDraft {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Table Row"

    @Property(
        title: "Row Name",
        description: "The short result that is read out when this row is rolled, such as Wolf Pack or Lost Traveler."
    )
    var name: String

    @Property(
        title: "Row Text",
        description: "Details of the result, such as numbers or what the players notice. Leave empty when the name says everything."
    )
    var text: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: text.map { "\($0)" })
    }

    init() {}
}

/// Creates a random table with its rows in one step. A table without a linked Dice is rolled by
/// position, so the order of the rows does not matter.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct CreateRandomTableIntent {
    static let title: LocalizedStringResource = "Create Random Table"
    static let description = IntentDescription(
        "Creates a random table with a name and a list of rows, such as encounters, loot or rumors. Each row is one possible result. The table is saved in the library and can be rolled on at any time.",
        categoryName: "Table",
        searchKeywords: ["random table", "encounter", "loot", "rumor", "generate", "list"]
    )

    /// More rows than this are a mistake of the request. The model is asked to shorten the list
    /// instead of the intent dropping the rest.
    static let maximumRows = 100

    static var parameterSummary: some ParameterSummary {
        Summary("Create table \(\.$name) with \(\.$rows)") {
            \.$details
        }
    }

    @Parameter(
        title: "Name",
        description: "The title of the new table, such as Forest Encounters.",
        requestValueDialog: .localized("What should the table be called?", bundle: .module)
    )
    var name: String

    @Parameter(
        title: "Description",
        description: "What the table is for, in a sentence. Leave empty when the request gives none."
    )
    var details: String?

    @Parameter(
        title: "Rows",
        description: "The possible results of the table, one row each.",
        requestValueDialog: .localized("Which rows should the table have?", bundle: .module)
    )
    var rows: [TableRowDraft]

    @Dependency var root: TableRootModel

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<TableEntity> & ProvidesDialog {
        try await requireReadyDatabase()
        let trimmedName = try requiredIntentName(name, parameter: $name, prompt: .localized("What should the table be called?", bundle: .module))
        let drafts = rows.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !drafts.isEmpty else {
            throw $rows.needsValueError(.localized("Which rows should the table have?", bundle: .module))
        }
        guard drafts.count <= Self.maximumRows else {
            throw $rows.needsValueError(.localized("That is too many rows. Which \(Self.maximumRows) rows matter most?", bundle: .module))
        }

        let model = TableModel(
            id: UUID(),
            name: trimmedName,
            description: details?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            entries: drafts.map { draft in
                root.editController.create(
                    name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    content: draft.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                )
            }
        )
        // Saved once, to the library also during a game, its links registered: row by row each one saved the whole table
        // with an undo step of its own.
        root.itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        try await root.itemController.saveForIntent()

        let created = root.itemController.itemSync(for: model.id) ?? model
        let entity = TableEntity(root: root, model: created)
        await indexIntentEntities([entity])

        return .result(value: entity, dialog: .localized("Created \"\(trimmedName)\".", bundle: .module))
    }
}

#endif
