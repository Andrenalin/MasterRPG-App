// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG
import TableRPG

/// Where the build of a generated adventure is.
struct AdventureGeneratorProgress: Equatable, Sendable {
    enum Step: Equatable, Sendable {
        /// Laying out and describing the place with this name, and deciding who is in it.
        case placing(String)
        case creatures
        case loot
        /// The first decision of a Co-Master story.
        case story
        case saving
    }

    var step: Step
    var completed: Int
    var total: Int
}

typealias AdventureGeneratorProgressHandler = @MainActor (AdventureGeneratorProgress) -> Void

/// The models that decide who and what is in the rooms. Tests replace them.
struct AdventureGeneratorWriters: Sendable {
    var encounters: @Sendable (AdventureEncounterRequest) async throws -> AdventureEncounterResult
    var loot: @Sendable (AdventureLootRequest) async throws -> [String]
    /// The words of the first decision of a Co-Master story; tests leave it empty, the story then has plain words.
    var choices: @Sendable (AdventureChoiceRequest) async throws -> AdventureChoiceTexts = { _ in AdventureChoiceTexts() }

    static let live = AdventureGeneratorWriters(
        encounters: { try await AdventureEncounterWriter().write($0) },
        loot: { try await AdventureLootWriter().write($0) },
        choices: { try await AdventureChoiceWriter().write($0) }
    )
}

enum AdventureGeneratorError: Error, Equatable {
    /// A map could not be saved.
    case saveFailed
}

extension AdventureRootModel {
    /// The real modules behind "New Adventure from Generator".
    @MainActor
    var generatorSteps: AdventureGeneratorSteps {
        AdventureGeneratorSteps(
            availableModels: { AdventureWriterModel.available },
            folders: { [characterRoot] in characterRoot.folderChoices() },
            outline: { try await AdventureOutlineWriter().write($0) },
            rewrite: { index, outline, request in
                try await AdventureOutlineWriter().rewrite(location: index, of: outline, request: request)
            },
            build: { [weak self] outline, settings, progress in
                try await self?.generateAdventure(outline: outline, settings: settings, progress: progress)
            }
        )
    }

    /// Makes the Adventure of an outline the game master accepted: a Map for every place with its rooms described, creatures
    /// from the chosen folders standing in them as hidden pins (new simple Characters for those the folders do not have),
    /// loot and needed items in the rooms' entries, one loot Table, and the Adventure with its overview, a place entry for
    /// every place and the ending. For a Co-Master game (`settings.coMaster`) the Adventure is a decision tree instead: a start
    /// with choices, a step for every place and three endings (see `AdventureGeneratorTree`). Nothing is saved until every place is laid out and stocked, so a cancelled run leaves
    /// nothing behind; a Map that cannot be saved ends the run with `AdventureGeneratorError.saveFailed`.
    /// - Returns: the id of the new Adventure.
    @MainActor
    func generateAdventure(
        outline: AdventureOutline, settings: AdventureGeneratorSettings, writers: AdventureGeneratorWriters = .live,
        progress: AdventureGeneratorProgressHandler
    ) async throws -> UUID {
        let language = OutputLanguage.forCurrentLocale().englishName
        let library = characterRoot.creatureCandidates(inFolders: settings.folderIds)
        var names = Dictionary(library.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let total = outline.locations.count

        struct Placed {
            var location: AdventureOutline.Location
            var draft: MapPlaceDraft
            var encounters: AdventureEncounterResult
        }
        var placed: [Placed] = []
        for (index, location) in outline.locations.enumerated() {
            progress(AdventureGeneratorProgress(step: .placing(location.name), completed: index, total: total))
            try Task.checkCancellation()
            let draft = try await mapRoot.draftPlace(MapPlaceRequest(
                placeName: location.place, roomCount: settings.placeSize.roomCount, condition: settings.condition(ofLocation: index),
                idea: "\(location.name). \(location.summary)", seed: settings.seed &+ UInt64(index) &* 7919,
                language: language, model: settings.model
            ))
            let theme = "\(location.place) \(location.name) \(location.foes) \(location.summary)"
            let encounters = try await writers.encounters(AdventureEncounterRequest(
                adventureTitle: outline.title, hook: outline.hook, type: settings.kind.englishName, tone: settings.tone.englishName,
                danger: settings.danger.englishName, locationName: location.name, place: location.place,
                locationSummary: location.summary, foes: location.foes, clue: location.clue,
                rooms: draft.rooms.map {
                    AdventureEncounterRequest.Room(number: $0.number, kind: $0.kind, name: $0.name, isPassage: $0.isPassage)
                },
                candidates: CreatureCandidateRanker.rank(
                    library, theme: theme, limit: settings.model.candidatesPerRequest, seed: settings.seed &+ UInt64(index)
                ),
                language: language, model: settings.model
            ))
            placed.append(Placed(location: location, draft: draft, encounters: encounters))
        }

        // The creatures the folders do not have become simple Characters in a folder of their own.
        progress(AdventureGeneratorProgress(step: .creatures, completed: 0, total: 0))
        try Task.checkCancellation()
        var newDescriptions: [String: String] = [:]
        var canonical: [String: String] = [:]
        for item in placed {
            for (name, text) in item.encounters.newCreatures.sorted(by: { $0.key < $1.key }) {
                let key = name.lowercased()
                if canonical[key] == nil {
                    canonical[key] = name
                    newDescriptions[name] = text
                }
            }
        }
        let created = characterRoot.addGeneratedCreatures(
            newDescriptions, folderName: String(localized: "Generated: \(outline.title)", bundle: .module)
        )
        for (name, id) in created { names[id] = name }

        progress(AdventureGeneratorProgress(step: .loot, completed: 0, total: 0))
        let loot = try await writers.loot(AdventureLootRequest(
            adventureTitle: outline.title, hook: outline.hook, tone: settings.tone.englishName,
            places: outline.locations.map(\.name), language: language, model: settings.model
        ))
        var lootTable: AdventureGeneratorAssembler.LootTable?
        if !loot.isEmpty {
            let name = String(localized: "Loot: \(outline.title)", bundle: .module)
            if let id = tableRoot.addLootTable(named: name, description: outline.hook, entries: loot) {
                lootTable = AdventureGeneratorAssembler.LootTable(id: id, name: name)
            }
        }

        var choiceTexts = AdventureChoiceTexts()
        if settings.coMaster != nil, let first = outline.locations.first {
            progress(AdventureGeneratorProgress(step: .story, completed: 0, total: 0))
            try Task.checkCancellation()
            choiceTexts = try await writers.choices(AdventureChoiceRequest(
                adventureTitle: outline.title, hook: outline.hook, type: settings.kind.englishName, tone: settings.tone.englishName,
                startPlace: first.place, firstPlaceName: first.name, firstPlaceSummary: first.summary, language: language,
                model: settings.model
            ))
        }

        var generated: [AdventureGeneratedLocation] = []
        for (index, item) in placed.enumerated() {
            progress(AdventureGeneratorProgress(step: .saving, completed: index, total: total))
            try Task.checkCancellation()
            var plans: [Int: AdventureResolvedRoom] = [:]
            for (number, room) in item.encounters.rooms {
                let creatures = room.creatures.compactMap { creature -> AdventureResolvedCreature? in
                    let id: UUID?
                    switch creature.source {
                    case let .library(libraryId): id = libraryId
                    case let .new(name): id = created[canonical[name.lowercased()] ?? name]
                    }
                    guard let id, let name = names[id] else { return nil }
                    return AdventureResolvedCreature(characterId: id, name: name, count: min(creature.count, settings.creatureLimit))
                }
                plans[number] = AdventureResolvedRoom(creatures: creatures, loot: room.loot, plot: room.plot)
            }
            var fill = MapPlaceFill()
            for room in item.draft.rooms {
                guard let plan = plans[room.number], !plan.isEmpty else { continue }
                fill.roomText[room.id] = AdventureGeneratorAssembler.roomText(plan, lootTable: lootTable)
                fill.pins[room.id] = AdventureGeneratorAssembler.pins(of: plan)
            }
            guard let saved = await mapRoot.savePlace(item.draft, fill: fill) else { throw AdventureGeneratorError.saveFailed }
            generated.append(AdventureGeneratedLocation(location: item.location, rooms: item.draft.rooms, saved: saved, plans: plans))
        }

        let adventureId = UUID()
        let entries = settings.coMaster == nil
            ? AdventureGeneratorAssembler.entries(outline: outline, locations: generated, lootTable: lootTable)
            : AdventureGeneratorTree.entries(
                adventureId: adventureId, outline: outline, locations: generated, lootTable: lootTable,
                words: AdventureGeneratorTree.Words(texts: choiceTexts)
            )
        let model = AdventureModel(id: adventureId, name: outline.title, description: outline.hook, entries: entries)
        itemController.replace(model: model, isInsert: true, forceSave: true)
        progress(AdventureGeneratorProgress(step: .saving, completed: total, total: total))
        return model.id
    }
}

#endif
