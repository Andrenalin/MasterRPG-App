// @copyright André Trettin

#if !os(tvOS)

import AppIntents
import CoreRPG
import Foundation

/// A section of an adventure that Siri writes from what the game master said ("a tavern brawl,
/// then the cellar with the rats"). It is a value, not an item of the library: only
/// `CreateAdventureOutlineIntent` turns it into an entry.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppEntity(.generable)
struct AdventureSectionDraft {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Adventure Section"

    @Property(
        title: "Section Title",
        description: "A short title for the scene, location or encounter, such as The Tavern Brawl."
    )
    var title: String

    @Property(
        title: "Section Text",
        description: "What happens in this section and what the game master needs to run it, in a few sentences. Plain text."
    )
    var text: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(text)")
    }

    init() {}
}

/// Creates an adventure with its sections in one step. Sections are what an outline spoken to Siri
/// consists of; adding them one by one with "Append Section to Adventure" would be a question per
/// section.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct CreateAdventureOutlineIntent {
    static let title: LocalizedStringResource = "Create Adventure Outline"
    static let description = IntentDescription(
        "Creates a new adventure with a name, a summary of its story and a list of sections, such as scenes, locations or encounters. The adventure is saved in the library and can be edited in the app.",
        categoryName: "Adventure",
        searchKeywords: ["campaign", "outline", "plot", "scenes", "one-shot", "quest", "plan"]
    )

    /// More sections than this are a mistake of the request, not an outline. The model is asked to
    /// shorten it instead of the intent dropping the rest.
    static let maximumSections = 40

    static var parameterSummary: some ParameterSummary {
        Summary("Create adventure \(\.$name) with \(\.$sections)") {
            \.$story
        }
    }

    @Parameter(
        title: "Name",
        description: "The title of the new adventure.",
        requestValueDialog: .localized("What should the adventure be called?", bundle: .module)
    )
    var name: String

    @Parameter(
        title: "Story",
        description: "A short summary of the adventure's story, such as its premise and goal. Leave empty when the request gives none."
    )
    var story: String?

    @Parameter(
        title: "Sections",
        description: "The scenes, locations or encounters of the adventure in the order they are played.",
        requestValueDialog: .localized("Which sections should the adventure have?", bundle: .module)
    )
    var sections: [AdventureSectionDraft]

    @Dependency var root: AdventureRootModel

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<AdventureEntity> & ProvidesDialog {
        try await requireReadyDatabase()
        let trimmedName = try requiredIntentName(name, parameter: $name, prompt: .localized("What should the adventure be called?", bundle: .module))
        // A draft the model left blank adds nothing. See `AdventureSectionDraft`.
        let drafts = sections.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !drafts.isEmpty else {
            throw $sections.needsValueError(.localized("Which sections should the adventure have?", bundle: .module))
        }
        guard drafts.count <= Self.maximumSections else {
            throw $sections.needsValueError(.localized("That is too many sections. Which \(Self.maximumSections) sections matter most?", bundle: .module))
        }

        let model = AdventureModel(id: UUID(), name: trimmedName, description: story?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        // Saved to the library also during a game, like `CreateAdventureIntent`.
        root.itemController.replace(model: model, isInsert: true, forceSave: true)
        for draft in drafts {
            let entry = root.editController.create(
                name: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
                content: draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            root.editController.add(entry: entry, itemId: model.id, forceSave: true)
        }
        try await root.itemController.saveForIntent()

        let created = root.itemController.itemSync(for: model.id) ?? model
        let entity = AdventureEntity(root: root, model: created)
        await indexIntentEntities([entity])

        return .result(value: entity, dialog: .localized("Created \"\(trimmedName)\".", bundle: .module))
    }
}

#endif
