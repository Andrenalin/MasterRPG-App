// @copyright André Trettin

#if !os(tvOS)

import AppIntents
import CoreRPG
import Foundation

/// A text entry of a character sheet that Siri writes from what the game master said ("gruff
/// innkeeper, secretly owes money to the thieves' guild"). It is a value, not an item of the
/// library: only `CreateCharacterWithEntriesIntent` turns it into an entry.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppEntity(.generable)
struct CharacterEntryDraft {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Character Entry"

    @Property(
        title: "Entry Name",
        description: "What the entry is about, in a word or two, such as Personality, Appearance, Secret or Goal."
    )
    var name: String

    @Property(
        title: "Entry Text",
        description: "The text of the entry, in a sentence or two. Plain text."
    )
    var text: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(text)")
    }

    init() {}
}

/// Creates a character, typically a non-player character, with text entries in one step. Numbers
/// such as hit points are changed afterwards with the Change Character Value tool.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct CreateCharacterWithEntriesIntent {
    static let title: LocalizedStringResource = "Create Character with Traits"
    static let description = IntentDescription(
        "Creates a character, such as a non-player character, with a name, a description and text entries like personality, appearance or secrets. The character is saved in the library and can be edited in the app.",
        categoryName: "Character",
        searchKeywords: ["NPC", "monster", "villain", "innkeeper", "personality", "new"]
    )

    /// More entries than this are a mistake of the request. The model is asked to shorten the list
    /// instead of the intent dropping the rest.
    static let maximumEntries = 40

    static var parameterSummary: some ParameterSummary {
        Summary("Create character \(\.$name) with \(\.$entries)") {
            \.$details
        }
    }

    @Parameter(
        title: "Name",
        description: "The name of the new character.",
        requestValueDialog: .localized("What should the character be called?", bundle: .module)
    )
    var name: String

    @Parameter(
        title: "Description",
        description: "A short description of the character, such as role and look. Leave empty when the request gives none."
    )
    var details: String?

    @Parameter(
        title: "Entries",
        description: "The text entries of the character sheet, one each.",
        requestValueDialog: .localized("Which entries should the character have?", bundle: .module)
    )
    var entries: [CharacterEntryDraft]

    @Dependency var root: CharacterRootModel

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<CharacterEntity> & ProvidesDialog {
        try await requireReadyDatabase()
        let trimmedName = try requiredIntentName(name, parameter: $name, prompt: .localized("What should the character be called?", bundle: .module))
        let drafts = entries.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !drafts.isEmpty else {
            throw $entries.needsValueError(.localized("Which entries should the character have?", bundle: .module))
        }
        guard drafts.count <= Self.maximumEntries else {
            throw $entries.needsValueError(.localized("That is too many entries. Which \(Self.maximumEntries) entries matter most?", bundle: .module))
        }

        let model = ValueModel(
            id: UUID(),
            name: trimmedName,
            description: details?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        )
        // Saved to the library also during a game, like `CreateCharacterIntent`.
        root.itemController.replace(model: model, isInsert: true, forceSave: true)
        for draft in drafts {
            let entry = root.editController.create(
                name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
                content: draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            root.editController.add(entry: entry, itemId: model.id, forceSave: true)
        }
        // The level or height the entries say.
        if let added = root.itemController.itemSync(for: model.id, noGame: true)?.copy() {
            added.takeSheetTraits { _ in nil }
            root.itemController.replace(model: added, isInsert: false, forceSave: true)
        }
        try await root.itemController.saveForIntent()

        let created = root.itemController.itemSync(for: model.id) ?? model
        let entity = CharacterEntity(root: root, model: created)
        await indexIntentEntities([entity])

        return .result(value: entity, dialog: .localized("Created \"\(trimmedName)\".", bundle: .module))
    }
}

#endif
