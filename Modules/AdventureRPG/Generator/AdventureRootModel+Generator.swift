// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG
import MapRPG
import PhotoRPG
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
        /// The model writes the descriptions and tags of what was made.
        case describing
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
    /// What the party finds and may do in the rooms of a place of a Co-Master story; tests leave it empty, the rooms then have plain
    /// sentences.
    var roomStories: @Sendable (AdventureRoomStoryRequest) async throws -> AdventureRoomStoryResult = { _ in AdventureRoomStoryResult() }
    /// The conversations in the villages of a Co-Master story; tests leave it empty, the talks then have plain questions.
    var talk: @Sendable (AdventureTalkRequest) async throws -> AdventureTalk = { _ in AdventureTalk() }
    /// The road, the entrance and the side scenes of a place of a Co-Master story; tests leave it empty, the scenes then have
    /// plain sentences.
    var scenes: @Sendable (AdventureSceneRequest) async throws -> AdventureScenes = { _ in AdventureScenes() }
    /// Names and describes the rooms of a place's Map with the chosen model; tests leave it empty, the rooms then have the
    /// generator's own words.
    var mapRooms: @Sendable (MapRoomWriterRequest, AdventureWriterModel) async throws -> MapRoomWriterResult = { _, _ in
        MapRoomWriterResult()
    }
    /// Makes a new person from the character Rules and returns its id; tests leave it empty, the person then is a simple
    /// Character like any creature.
    var person: @MainActor @Sendable (CharacterRootModel, AdventurePersonRequest) async throws -> UUID? = { _, _ in nil }
    /// Writes the description and the tags of everything the run made, in the output language ("Extract Information" of every
    /// item, with the progress as done and total); tests leave it empty, the items then keep the texts of the generator.
    var describe: @MainActor @Sendable (
        _ groups: [ImportedSummaryExtractor.Group], _ language: OutputLanguage, _ progress: @MainActor (Int, Int) -> Void
    ) async -> Void = { _, _, _ in }

    static let live = AdventureGeneratorWriters(
        encounters: { try await AdventureEncounterWriter().write($0) },
        loot: { try await AdventureLootWriter().write($0) },
        choices: { try await AdventureChoiceWriter().write($0) },
        roomStories: { try await AdventureRoomStoryWriter().write($0) },
        talk: { try await AdventureStoryWriter().talk($0) },
        scenes: { try await AdventureStoryWriter().scenes($0) },
        mapRooms: { try await MapRoomWriter(only: $1).write($0) },
        person: { characters, request in
            try await characters.generateCharacter(
                ruleId: request.ruleId, levelUpRuleId: request.levelUpRuleId, level: request.level, name: request.name,
                concept: request.concept, description: request.description, model: request.model,
                language: request.language
            )
        },
        describe: { groups, language, progress in
            await ImportedSummaryExtractor.run(groups, pdfName: nil, language: language, progress: { progress($0, $1) })
        }
    )
}

/// A new person of a story to be made from the character Rules.
struct AdventurePersonRequest: Sendable, Equatable {
    var ruleId: UUID
    var levelUpRuleId: UUID?
    var level: Int
    var name: String
    /// What the story says about the person, for the model that fits the Character.
    var concept: String
    var description: String
    var model: AdventureWriterModel
    /// The language of the story in English: that of the Adventure, not of the Rule.
    var language: String
}

enum AdventureGeneratorError: Error, Equatable {
    /// A map could not be saved.
    case saveFailed
}

/// The new Adventure, and what of it the model did not write.
struct AdventureGeneratorOutcome: Equatable, Sendable {
    var adventureId: UUID
    /// The names of the places with rooms no request wrote.
    var incompletePlaces: [String] = []
    var isLootMissing = false
    var isStoryMissing = false

    /// `nil` when everything was written.
    var missingParts: String? {
        var sentences: [String] = []
        if !incompletePlaces.isEmpty {
            sentences.append(String(localized: "Some rooms were not written in: \(incompletePlaces.formatted(.list(type: .and))).", bundle: .module))
        }
        if isLootMissing { sentences.append(String(localized: "The loot table could not be written.", bundle: .module)) }
        if isStoryMissing { sentences.append(String(localized: "Parts of the story have plain words.", bundle: .module)) }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }
}

/// What a build has saved so far: taken out again when the build does not finish.
private struct AdventureGeneratorSaved {
    var characterIds: [UUID] = []
    var tableIds: [UUID] = []
    var mapIds: [UUID] = []
    var photoIds: [UUID] = []
}

extension AdventureRootModel {
    /// The real modules behind "New Adventure from Generator".
    @MainActor
    var generatorSteps: AdventureGeneratorSteps {
        AdventureGeneratorSteps(
            availableModels: { AdventureWriterModel.available },
            folders: { [characterRoot] in characterRoot.folderChoices() },
            tableFolders: { [tableRoot] in tableRoot.folderChoices() },
            outline: { try await AdventureOutlineWriter().write($0) },
            rewrite: { index, outline, request in
                try await AdventureOutlineWriter().rewrite(location: index, of: outline, request: request)
            },
            build: { [weak self] outline, settings, progress in
                try await self?.generateAdventure(outline: outline, settings: settings, progress: progress)
            },
            characterRules: { [characterRoot] in characterRoot.characterRuleChoices() }
        )
    }

    /// Makes the Adventure of an outline the game master accepted: a Map for every place with its rooms described, creatures
    /// from the chosen folders standing in them as hidden pins (new simple Characters for those the folders do not have),
    /// loot and needed items in the rooms' entries, one loot Table, and the Adventure with its overview, a place entry for
    /// every place and the ending. For a Co-Master game (`settings.coMaster`) the Adventure is a decision tree instead: a start
    /// with choices, a step for every place and three endings (see `AdventureGeneratorTree`). Every request to the writing model
    /// is made before anything is saved, and what was saved is taken out again when the run is cancelled or a Map cannot be
    /// saved (`AdventureGeneratorError.saveFailed`): a run that does not finish leaves nothing behind. A request that fails in a
    /// way every further one would repeat (`AdventureWriterFailure.stopsTheRun`) ends the run; any other leaves its part out,
    /// which the outcome names.
    @MainActor
    func generateAdventure(
        outline: AdventureOutline, settings: AdventureGeneratorSettings, writers: AdventureGeneratorWriters = .live,
        progress: AdventureGeneratorProgressHandler
    ) async throws -> AdventureGeneratorOutcome {
        guard !AdventureWriterFailure.isQuotaReached(for: settings.model) else { throw AdventureWriterFailure.privateCloud }
        var incompletePlaces: [String] = []
        let outline = AdventureGeneratorAssembler.normalized(outline)
        let language = settings.language.englishName
        let library = characterRoot.creatureCandidates(inFolders: settings.folderIds)
        var names = Dictionary(library.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var levels = Dictionary(
            library.compactMap { candidate in candidate.level.map { (candidate.id, $0) } }, uniquingKeysWith: { first, _ in first }
        )
        let total = outline.locations.count

        struct Placed {
            var location: AdventureOutline.Location
            var draft: MapPlaceDraft
            var encounters: AdventureEncounterResult
            /// What the party finds and may do in the rooms (a Co-Master story only).
            var roomStories = AdventureRoomStoryResult()
        }
        var placed: [Placed] = []
        for (index, location) in outline.locations.enumerated() {
            progress(AdventureGeneratorProgress(step: .placing(location.name), completed: index, total: total))
            try Task.checkCancellation()
            let draft = try await mapRoot.draftPlace(MapPlaceRequest(
                placeName: location.place, roomCount: settings.placeSize.roomCount, condition: settings.condition(ofLocation: index),
                idea: "\(location.name). \(location.summary)", seed: settings.seed &+ UInt64(index) &* 7919,
                language: language, model: settings.model
            ), writeRooms: { try await writers.mapRooms($0, settings.model) })
            let theme = "\(location.place) \(location.name) \(location.foes) \(location.summary)"
            var encounters = try await writers.encounters(AdventureEncounterRequest(
                adventureTitle: outline.title, hook: outline.hook, type: settings.typeDescription, tone: settings.toneDescription,
                danger: settings.danger.englishName, locationName: location.name, place: location.place,
                locationSummary: location.summary, foes: location.foes, clue: location.clue,
                rooms: draft.rooms.map {
                    AdventureEncounterRequest.Room(number: $0.number, kind: $0.kind, name: $0.name, isPassage: $0.isPassage)
                },
                candidates: CreatureCandidateRanker.rank(
                    library, theme: theme, limit: settings.model.candidatesPerRequest, seed: settings.seed &+ UInt64(index),
                    partyLevel: settings.effectivePartyLevel
                ),
                language: language, model: settings.model, partyLevel: settings.effectivePartyLevel,
                addsStoryPeople: settings.creationRuleId != nil
            ))
            var roomStories = AdventureRoomStoryResult()
            if settings.coMaster != nil {
                // Before the room stories, which tell of the creatures that stand there.
                AdventureFightPlan.apply(
                    to: &encounters, rooms: draft.rooms, danger: settings.danger, seed: settings.seed &+ UInt64(index)
                )
                // One more request for the place: what is found and heard in its rooms, and the risks to take. The foes are named as
                // the encounter writer chose them, before the new Characters exist.
                let rooms = draft.rooms.filter { !$0.isPassage }.map { room -> AdventureRoomStoryRequest.Room in
                    let plan = encounters.rooms[room.number]
                    let foes = (plan?.creatures ?? []).map { creature -> String in
                        switch creature.source {
                        case let .library(id): names[id] ?? ""
                        case let .new(name): name
                        }
                    }.filter { !$0.isEmpty }.joined(separator: ", ")
                    return AdventureRoomStoryRequest.Room(
                        number: room.number, kind: room.kind, name: room.name, foes: foes, loot: plan?.loot ?? "", plot: plan?.plot ?? ""
                    )
                }
                roomStories = try await writers.roomStories(AdventureRoomStoryRequest(
                    adventureTitle: outline.title, hook: outline.hook, tone: settings.toneDescription, locationName: location.name,
                    place: location.place, locationSummary: location.summary, rooms: rooms, language: language, model: settings.model
                ))
            }
            // The map's writer counts only when a request of it failed: without a model the generator's own words are the text.
            let isMapUnwritten = draft.unwrittenRoomCount > 0 && draft.writerFailure != nil
            if !encounters.failedRooms.isEmpty || !roomStories.failedRooms.isEmpty || isMapUnwritten {
                incompletePlaces.append(location.name)
            }
            placed.append(Placed(location: location, draft: draft, encounters: encounters, roomStories: roomStories))
        }

        // The other texts of the model, still before anything is saved.
        var outcome = AdventureGeneratorOutcome(adventureId: UUID(), incompletePlaces: incompletePlaces)
        progress(AdventureGeneratorProgress(step: .loot, completed: 0, total: 0))
        try Task.checkCancellation()
        var loot: [String] = []
        do {
            loot = try await writers.loot(AdventureLootRequest(
                adventureTitle: outline.title, hook: outline.hook, tone: settings.toneDescription,
                places: outline.locations.map(\.name), language: language, model: settings.model
            ))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let failure = AdventureWriterFailure(error)
            if failure.stopsTheRun { throw failure }
            outcome.isLootMissing = true
        }

        // A Solo Game's places lie in a world the party travels through: a region with a village for each of them.
        var world: MapWorldPlan?
        var stories: [AdventureStoryPlace] = []
        if let coMaster = settings.coMaster {
            progress(AdventureGeneratorProgress(step: .story, completed: 0, total: total))
            try Task.checkCancellation()
            world = await mapRoot.planWorld(MapWorldRequest(
                regionName: AdventureGeneratorLanguage.text("The lands of \(outline.title)", code: settings.language.id),
                regionSummary: outline.hook,
                places: placed.map { MapWorldRequest.Place(name: $0.location.name, summary: $0.location.summary) },
                period: settings.period, seed: settings.seed, languageCode: settings.language.id
            ))
            for (index, item) in placed.enumerated() {
                progress(AdventureGeneratorProgress(step: .story, completed: index, total: total))
                try Task.checkCancellation()
                let site = world.flatMap { index < $0.sites.count ? $0.sites[index] : nil }
                let written = try await story(
                    of: item.location, site: site, regionMapId: world?.regionMapId, amount: coMaster.story, outline: outline,
                    settings: settings, writers: writers
                )
                stories.append(written.place)
                if written.isMissing { outcome.isStoryMissing = true }
            }
        }

        // What is hidden at each place of a Solo Game: one of the game master's own Tables where one fits, else a new one.
        var placeLoot: [Int: [String]] = [:]
        if settings.coMaster != nil {
            let own = AdventureLootMatcher.matches(
                for: placed.map { "\($0.location.name) \($0.location.place) \($0.location.summary) \($0.location.foes)" },
                in: tableRoot.tableCandidates(inFolders: settings.tableFolderIds)
            )
            for (index, item) in placed.enumerated() {
                if let table = own[index] {
                    stories[index].lootTable = AdventureGeneratorAssembler.LootTable(id: table.id, name: table.name)
                    continue
                }
                progress(AdventureGeneratorProgress(step: .loot, completed: index, total: total))
                try Task.checkCancellation()
                do {
                    let entries = try await writers.loot(AdventureLootRequest(
                        adventureTitle: outline.title, hook: item.location.summary, tone: settings.toneDescription,
                        places: [item.location.name], count: 8, language: language, model: settings.model
                    ))
                    if !entries.isEmpty { placeLoot[index] = entries }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let failure = AdventureWriterFailure(error)
                    if failure.stopsTheRun { throw failure }
                    outcome.isLootMissing = true
                }
            }
        }

        var choiceTexts = AdventureChoiceTexts()
        if settings.coMaster != nil, let first = outline.locations.first {
            try Task.checkCancellation()
            do {
                choiceTexts = try await writers.choices(AdventureChoiceRequest(
                    adventureTitle: outline.title, hook: outline.hook, type: settings.typeDescription, tone: settings.toneDescription,
                    startPlace: first.place, firstPlaceName: first.name, firstPlaceSummary: first.summary, language: language,
                    model: settings.model
                ))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let failure = AdventureWriterFailure(error)
                if failure.stopsTheRun { throw failure }
                outcome.isStoryMissing = true
            }
        }

        // The creatures the folders do not have become simple Characters in a folder of their own.
        progress(AdventureGeneratorProgress(step: .creatures, completed: 0, total: 0))
        try Task.checkCancellation()
        var newDescriptions: [String: String] = [:]
        var newLevels: [String: Int] = [:]
        var canonical: [String: String] = [:]
        let shortNames = AdventureGeneratorAssembler.shortNames(among: Set(placed.flatMap { $0.encounters.people.keys }))
        for item in placed {
            for (name, text) in item.encounters.newCreatures.sorted(by: { $0.key < $1.key }) {
                let key = name.lowercased()
                if canonical[key] == nil, shortNames[key] == nil {
                    canonical[key] = name
                    newDescriptions[name] = text
                    // What the story demands, else about as strong as the party.
                    var random = SystemRandomNumberGenerator()
                    let person = item.encounters.people[name]
                        ?? AdventurePerson(isFoe: true, level: item.encounters.newLevels[name])
                    newLevels[name] = person.level(partyLevel: settings.effectivePartyLevel, using: &random)
                }
            }
        }
        for (short, full) in shortNames { canonical[short] = canonical[full.lowercased()] }
        // Everything the run makes stands in a folder named like the Adventure: Characters, Tables, Maps and their Photos.
        let folderName = outline.title.trimmingCharacters(in: .whitespacesAndNewlines)
        // A "new" creature the library already has, outside the chosen folders or beyond those offered, is that one.
        var created = characterRoot.monsterIds(named: Array(newDescriptions.keys))
        for name in created.keys { newDescriptions[name] = nil }
        for (name, id) in created { names[id] = name }
        var saved = AdventureGeneratorSaved()
        var lootTable: AdventureGeneratorAssembler.LootTable?
        var generated: [AdventureGeneratedLocation] = []
        var madeFromRules: [UUID] = []
        do {
            // People are made from the character Rules, when one is chosen; monsters and animals stay simple Characters.
            if let ruleId = settings.creationRuleId {
                let people = placed.reduce(into: [String: AdventurePerson]()) { people, item in
                    for (name, person) in item.encounters.people where people[name.lowercased()] == nil {
                        people[name.lowercased()] = person
                    }
                }
                for name in newDescriptions.keys.sorted() {
                    guard let person = people[name.lowercased()], let description = newDescriptions[name] else { continue }
                    try Task.checkCancellation()
                    let level = newLevels[name] ?? settings.effectivePartyLevel
                    let role = person.isFoe ? "a foe of the party" : "\(person.importance.rawValue) person of the story"
                    let request = AdventurePersonRequest(
                        ruleId: ruleId, levelUpRuleId: settings.levelUpRuleId, level: level, name: name,
                        concept: "\(name), \(role). \(description) Story: \(outline.title). \(outline.hook)",
                        description: description, model: settings.model, language: language
                    )
                    guard let id = try await writers.person(characterRoot, request) else { continue }
                    saved.characterIds.append(id)
                    madeFromRules.append(id)
                    names[id] = name
                    levels[id] = level
                    created[name] = id
                    newDescriptions[name] = nil
                }
            }
            // Monsters, animals and people no Rule made get the blueprint of the creation Rule, when one is chosen.
            var madeFromBlueprint: [UUID] = []
            if let ruleId = settings.creationRuleId {
                for name in newDescriptions.keys.sorted() {
                    try Task.checkCancellation()
                    guard let id = await characterRoot.addCreature(
                        ofRule: ruleId, name: name, description: newDescriptions[name] ?? "",
                        level: newLevels[name] ?? ValueModel.defaultLevel
                    ) else { continue }
                    saved.characterIds.append(id)
                    madeFromBlueprint.append(id)
                    names[id] = name
                    levels[id] = newLevels[name]
                    created[name] = id
                    newDescriptions[name] = nil
                }
            }
            let added = characterRoot.addGeneratedCreatures(
                newDescriptions, folderName: folderName, levels: newLevels, filing: madeFromRules + madeFromBlueprint
            )
            saved.characterIds += Array(added.values)
            for (name, id) in added {
                names[id] = name
                levels[id] = newLevels[name]
                created[name] = id
            }

            // The adventure's own Table first, then one for every place that needs one.
            var drafts: [TableLootDraft] = []
            if !loot.isEmpty {
                let name = String(localized: "Loot: \(outline.title)", bundle: .module)
                drafts.append(TableLootDraft(name: name, description: outline.hook, entries: loot))
            }
            let placeIndices = placeLoot.keys.sorted()
            for index in placeIndices {
                let location = placed[index].location
                let name = String(localized: "Loot: \(location.name)", bundle: .module)
                drafts.append(TableLootDraft(name: name, description: location.summary, entries: placeLoot[index] ?? []))
            }
            saved.tableIds = tableRoot.addLootTables(drafts, folderName: folderName)
            var tables = zip(drafts, saved.tableIds).map { AdventureGeneratorAssembler.LootTable(id: $1, name: $0.name) }
            if !loot.isEmpty, !tables.isEmpty { lootTable = tables.removeFirst() }
            for (index, table) in zip(placeIndices, tables) where index < stories.count { stories[index].lootTable = table }

            if let world {
                guard let savedWorld = await mapRoot.saveWorld(world) else {
                    // Cancelled is no failed save: it goes back to the outline without an alert.
                    try Task.checkCancellation()
                    throw AdventureGeneratorError.saveFailed
                }
                saved.mapIds += savedWorld.mapIds
                saved.photoIds += savedWorld.photoIds
            }

            for (index, item) in placed.enumerated() {
                progress(AdventureGeneratorProgress(step: .saving, completed: index, total: total))
                try Task.checkCancellation()
                var plans: [Int: AdventureResolvedRoom] = [:]
                for (number, room) in item.encounters.rooms {
                    // The limit is for the room: several kinds of creature share it.
                    var free = settings.creatureLimit
                    let creatures = room.creatures.compactMap { creature -> AdventureResolvedCreature? in
                        let id: UUID?
                        switch creature.source {
                        case let .library(libraryId): id = libraryId
                        case let .new(name): id = created[canonical[name.lowercased()] ?? name]
                        }
                        guard let id, let name = names[id], free > 0 else { return nil }
                        let limit = CoMasterPlan.creatureLimit(
                            settings.creatureLimit, level: levels[id], partyLevel: settings.effectivePartyLevel
                        )
                        let count = min(creature.count, free, limit)
                        free -= count
                        return AdventureResolvedCreature(characterId: id, name: name, count: count)
                    }
                    plans[number] = AdventureResolvedRoom(creatures: creatures, loot: room.loot, plot: room.plot)
                }
                var fill = MapPlaceFill()
                // A Solo Game's rooms get an entry of the Adventure each: its id and what the party may do there.
                var roomEntryIds: [UUID: UUID] = [:]
                var roomActions: [UUID: [String]] = [:]
                for room in item.draft.rooms {
                    let plan = plans[room.number] ?? AdventureResolvedRoom()
                    var lines: [String] = []
                    if !plan.isEmpty {
                        lines.append(AdventureGeneratorAssembler.roomText(plan, lootTable: lootTable))
                        fill.pins[room.id] = AdventureGeneratorAssembler.pins(of: plan)
                    }
                    if settings.coMaster != nil, !room.isPassage {
                        // What the party finds and may do here stands in the room's entry of the Adventure, which the Map links.
                        let entryId = UUID()
                        roomEntryIds[room.id] = entryId
                        let sleepRoll = room.isForSleeping
                            ? AdventureStorySkill.stealth.roll(.of(settings.danger, turn: room.number), code: settings.language.id)
                            : nil
                        roomActions[room.id] = AdventureRoomStoryAssembler.actions(
                            for: plan, written: item.roomStories.rooms[room.number], languageCode: settings.language.id,
                            sleepRoll: sleepRoll
                        ).lines
                        lines.append(LinkBuilder.markdown(name: outline.title, module: .adventure, itemId: outcome.adventureId, entryId: entryId))
                    }
                    if !lines.isEmpty { fill.roomText[room.id] = lines.joined(separator: "\n") }
                }
                // The building of the place in its village opens the place's Map.
                let site = world.flatMap { index < $0.sites.count ? $0.sites[index] : nil }
                guard let place = await mapRoot.savePlace(
                    item.draft, fill: fill, mainMapId: site?.placeMapId, parentMapId: site?.villageMapId
                ) else { throw AdventureGeneratorError.saveFailed }
                saved.mapIds += place.mapIds
                saved.photoIds += place.photoIds
                let roomEntries = roomEntries(
                    for: item.draft.rooms, of: item.location.name, saved: place, entryIds: roomEntryIds, actions: roomActions
                )
                generated.append(AdventureGeneratedLocation(
                    location: item.location, rooms: item.draft.rooms, saved: place, plans: plans, roomEntries: roomEntries
                ))
            }
            try Task.checkCancellation()
        } catch {
            // In a task of its own: the cancelled one must not stop the deleting.
            let unfinished = saved
            await Task { await self.discard(unfinished) }.value
            throw error
        }

        // The region and the villages first, then the places.
        let mapIds = saved.mapIds
        let photoIds = saved.photoIds
        await mapRoot.fileGeneratedMaps(mapIds, photoIds: photoIds, folderName: folderName)

        let adventureId = outcome.adventureId
        let entries = settings.coMaster == nil
            ? AdventureGeneratorAssembler.entries(outline: outline, locations: generated, lootTable: lootTable)
            : AdventureGeneratorTree.entries(
                adventureId: adventureId, outline: outline, locations: generated, lootTable: lootTable,
                words: AdventureGeneratorTree.Words(texts: choiceTexts, code: settings.language.id), story: stories,
                telling: AdventureGeneratorTree.Telling(
                    amount: settings.coMaster?.story ?? .medium, danger: settings.danger, seed: settings.seed
                )
            )
        let model = AdventureModel(id: adventureId, name: outline.title, description: outline.hook, entries: entries)
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        progress(AdventureGeneratorProgress(step: .saving, completed: total, total: total))

        // The model describes what was made and gives it tags, in the output language. A best effort: an item the model fails on
        // keeps the text the generator wrote.
        var groups: [ImportedSummaryExtractor.Group] = []
        if !saved.tableIds.isEmpty { groups.append(tableRoot.summaryGroup(ofTables: saved.tableIds.map { ($0, nil) })) }
        groups.append(ImportedSummaryExtractor.Group(
            extractor: mapRoot.summaryExtractor, items: mapIds.map { ImportedSummaryExtractor.Item(id: $0) }
        ))
        groups.append(ImportedSummaryExtractor.Group(
            extractor: characterRoot.generatedSummaryExtractor(story: "\(outline.title). \(outline.hook)"),
            // A person made from the Rules keeps what the model wrote for it, else what the story says.
            items: created.values.filter { !madeFromRules.contains($0) }.map { ImportedSummaryExtractor.Item(id: $0) }
        ))
        groups.append(ImportedSummaryExtractor.Group(extractor: summaryExtractor, items: [ImportedSummaryExtractor.Item(id: model.id)]))
        progress(AdventureGeneratorProgress(step: .describing, completed: 0, total: groups.reduce(0) { $0 + $1.items.count }))
        await writers.describe(groups, settings.language) { done, count in
            progress(AdventureGeneratorProgress(step: .describing, completed: done, total: count))
        }
        mapRoot.copyDescriptions(ofMaps: mapIds)
        return outcome
    }

    /// The conversations and scenes of one place of a Solo Game, and whether a request for them failed.
    @MainActor
    private func story(
        of location: AdventureOutline.Location, site: MapWorldPlan.Site?, regionMapId: UUID?, amount: CoMasterStoryAmount,
        outline: AdventureOutline, settings: AdventureGeneratorSettings, writers: AdventureGeneratorWriters
    ) async throws -> (place: AdventureStoryPlace, isMissing: Bool) {
        var place = AdventureStoryPlace()
        var isMissing = false
        if let site, let regionMapId {
            place.village = AdventureStoryVillage(
                name: site.villageName, regionMapId: regionMapId, regionRoomId: site.regionRoomId, mapId: site.villageMapId,
                innRoomId: site.innRoomId, innName: site.innName, placeRoomId: site.placeRoomId
            )
        }
        let villageName = site?.villageName ?? location.name
        let language = settings.language.englishName
        /// A request that fails in a way every further one would repeat ends the run; any other leaves its part plain.
        func request<T>(_ work: () async throws -> T) async throws -> T? {
            do {
                return try await work()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let failure = AdventureWriterFailure(error)
                if failure.stopsTheRun { throw failure }
                isMissing = true
                return nil
            }
        }
        place.scenes = try await request {
            try await writers.scenes(AdventureSceneRequest(
                adventureTitle: outline.title, hook: outline.hook, tone: settings.toneDescription, villageName: villageName,
                placeName: location.name, place: location.place, placeSummary: location.summary, foes: location.foes,
                clue: location.clue, language: language, model: settings.model
            ))
        } ?? AdventureScenes()
        var roles = ["the host of the inn \(site?.innName ?? "")"]
        if amount == .huge { roles.append("an old traveller who knows the land and is not the host of the inn") }
        for role in roles {
            let talk = try await request {
                try await writers.talk(AdventureTalkRequest(
                    adventureTitle: outline.title, hook: outline.hook, tone: settings.toneDescription, villageName: villageName,
                    role: role, placeName: location.name, placeSummary: location.summary, clue: location.clue, language: language,
                    model: settings.model
                ))
            }
            place.talks.append(talk ?? AdventureTalk())
        }
        return (place, isMissing)
    }

    /// The entries of the rooms of a Solo Game's place: a link to the room on its Map, what the Map says there and what the
    /// party may do there.
    @MainActor
    private func roomEntries(
        for rooms: [MapPlaceRoom], of placeName: String, saved: MapPlaceSaved, entryIds: [UUID: UUID],
        actions: [UUID: [String]]
    ) -> [AdventureEntryModel] {
        rooms.compactMap { room in
            guard let entryId = entryIds[room.id], let mapId = saved.mapOfRoom[room.id],
                  let map = mapRoot.itemControllable.itemSync(for: mapId) as? MapModel,
                  let onMap = map.entries.first(where: { $0.id == room.id }) else { return nil }
            // The link back to this entry is no part of it.
            let text = onMap.content.components(separatedBy: "\n").filter { !$0.contains(entryId.uuidString) }
                .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let link = LinkBuilder.markdown(name: onMap.name, module: .map, itemId: mapId, entryId: room.id)
            let content = [
                "\(CoMasterTree.roomMarker) \(link)", text, (actions[room.id] ?? []).joined(separator: "\n")
            ].filter { !$0.isEmpty }.joined(separator: "\n\n")
            return AdventureEntryModel(id: entryId, name: "\(placeName) – \(onMap.name)", content: content)
        }
    }

    /// Takes out what a build that does not finish has saved, the folders it made for it included.
    @MainActor
    private func discard(_ saved: AdventureGeneratorSaved) async {
        let characters = characterRoot.itemControllable
        let characterFolderId = saved.characterIds.first.flatMap { (characters.itemSync(for: $0) as? ValueModel)?.parentId }
        let tableFolderId = saved.tableIds.first.flatMap { (tableRoot.itemControllable.itemSync(for: $0) as? TableModel)?.parentId }
        // A Character made on a template may have groups, which its deletion would leave in the library.
        let groupIds = saved.characterIds.flatMap { characterRoot.groupIds(of: $0) }
        for id in saved.characterIds + groupIds { await characterRoot.editControllable.delete(itemId: id) }
        if let characterFolderId { await characterRoot.editControllable.delete(itemId: characterFolderId) }
        for id in saved.tableIds { await tableRoot.editControllable.delete(itemId: id) }
        if let tableFolderId { await tableRoot.editControllable.delete(itemId: tableFolderId) }
        for id in saved.mapIds { await mapRoot.editControllable.delete(itemId: id) }
        for id in saved.photoIds { await photoRoot.editControllable.delete(itemId: id) }
    }
}

#endif
