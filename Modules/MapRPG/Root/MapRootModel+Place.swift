// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import PhotoRPG

/// How worn a generated place is.
public enum MapPlaceCondition: Int, Sendable, CaseIterable {
    case intact, worn, abandoned, ruined

    var generatorCondition: MapGeneratorCondition {
        switch self {
        case .intact: .intact
        case .worn: .worn
        case .abandoned: .abandoned
        case .ruined: .ruined
        }
    }
}

/// What a place for an adventure is asked to be: the generator's questions an adventure can answer.
public struct MapPlaceRequest: Sendable, Equatable {
    /// The English name of the kind of place (`MapPlaces.choices`).
    public var placeName: String
    public var roomCount: Int
    public var condition: MapPlaceCondition
    /// What the game master and the outline say about the place; only the writing model reads it.
    public var idea: String
    public var seed: UInt64
    /// The English name of the language to write in.
    public var language: String
    public var model: AdventureWriterModel

    public init(placeName: String, roomCount: Int, condition: MapPlaceCondition, idea: String, seed: UInt64, language: String, model: AdventureWriterModel) {
        self.placeName = placeName
        self.roomCount = roomCount
        self.condition = condition
        self.idea = idea
        self.seed = seed
        self.language = language
        self.model = model
    }
}

/// The kinds of place the generator can build.
public enum MapPlaces {
    /// Every kind of place with a few words on what it is, for the outline writer.
    public static var choices: [AdventurePlaceChoice] {
        MapPeriod.allCases.flatMap(choices(in:))
    }

    /// The kinds of place of one period.
    public static func choices(in period: MapPeriod) -> [AdventurePlaceChoice] {
        MapGeneratorPurpose.allCases.filter { $0.period == period }.map { purpose in
            let structure = defaultStructure(of: purpose)
            let words = structure == .building ? "building" : structure == .dungeon ? "dungeon" : "cave"
            return AdventurePlaceChoice(name: purpose.englishName, blurb: "a \(words)")
        }
    }

    /// The name of a kind of place in the app's language ("Tavern"); the English name itself when it is unknown.
    public static func title(of name: String) -> String {
        purpose(named: name).map { String(localized: $0.title) } ?? name
    }

    static func purpose(named name: String) -> MapGeneratorPurpose? {
        MapGeneratorPurpose.allCases.first { $0.englishName == name }
    }

    /// The first way the purpose is built: a temple is a building (its crypt is a cellar), a crypt a dungeon.
    static func defaultStructure(of purpose: MapGeneratorPurpose) -> MapGeneratorStructure {
        purpose.structures.first ?? .dungeon
    }

    /// Whether the kind of place has rooms below the ground floor by default: a temple, a manor, a fortress or a tavern.
    static func hasCellar(_ purpose: MapGeneratorPurpose) -> Bool {
        [.temple, .manor, .fortress, .tavern, .library, .bar, .hospital, .policeStation].contains(purpose)
    }
}

/// A numbered room of a generated place.
public struct MapPlaceRoom: Sendable, Equatable, Identifiable {
    /// The id of the room's entry on its Map.
    public var id: UUID
    public var number: Int
    /// What the room is for, in English ("common room").
    public var kind: String
    public var name: String
    /// Halls, stairs and the like: a place to pass, not to stay.
    public var isPassage: Bool
    public var story: Int
    /// A bedroom, a barracks and the like: whoever is there may be asleep.
    public var isForSleeping = false
}

/// A place made and described, not saved yet. The rooms are known, so that people and loot can be put in them before the maps
/// are saved with them.
public struct MapPlaceDraft: Sendable {
    let result: MapGeneratorResult
    public var title: String { result.title }
    public var summary: String { result.summary }
    public let rooms: [MapPlaceRoom]
    /// The language the place is written in ("de"); the generator's own words, where no model wrote them, are in it too. `nil`
    /// is the app's language.
    let languageCode: String?
    /// The kind of place, in English.
    public var placeName: String { result.settings.purpose.englishName }
    /// How many rooms the writing model could not describe; they have the generator's own words.
    public var unwrittenRoomCount = 0
    /// What the writer's first failed request said.
    public var writerFailure: String?
}

extension MapRootModel {
    /// Lays out a place and has the chosen model name and describe its rooms. Nothing is saved. A room the model does not
    /// describe keeps the generator's own text.
    /// - Parameter writeRooms: who names and describes the rooms; `nil` is the model the request chose. Tests replace it.
    @MainActor
    public func draftPlace(
        _ request: MapPlaceRequest,
        writeRooms: (@Sendable (MapRoomWriterRequest) async throws -> MapRoomWriterResult)? = nil
    ) async throws -> MapPlaceDraft {
        let purpose = MapPlaces.purpose(named: request.placeName) ?? .house
        var settings = MapGeneratorSettings()
        settings.purpose = purpose
        settings.structure = MapPlaces.defaultStructure(of: purpose)
        settings.roomCount = request.roomCount
        settings.condition = request.condition.generatorCondition
        settings.idea = request.idea
        settings.seed = max(request.seed, 1)
        settings.hasCellar = MapPlaces.hasCellar(purpose)
        settings.floors = max(1, request.roomCount / 6)
        settings = settings.normalized()
        // The generator's own words (the rooms no model wrote, the labels in an entry) follow the story's language, not the app's.
        let languageCode = OutputLanguage.supported.first { $0.englishName == request.language }?.id
        var result = await MapGeneratorLanguage.withAsync(code: languageCode) { await Self.place(for: settings) }
        let writerRequest = result.writerRequest(language: request.language)
        let written = if let writeRooms {
            try await writeRooms(writerRequest)
        } else {
            try await MapRoomWriter(only: request.model).write(writerRequest)
        }
        result = result.applying(written)
        let rooms = result.rooms.compactMap { room -> MapPlaceRoom? in
            guard let number = room.number, let kind = room.kind else { return nil }
            return MapPlaceRoom(
                id: room.id, number: number, kind: kind.englishName, name: room.title,
                isPassage: kind.profile.isCirculation, story: room.story, isForSleeping: kind.isForSleeping
            )
        }
        return MapPlaceDraft(
            result: result, rooms: rooms, languageCode: languageCode,
            unwrittenRoomCount: written.missing.count, writerFailure: written.failure
        )
    }

    /// The layout of a place, off the main actor: a large one takes a noticeable part of a second.
    @concurrent
    nonisolated private static func place(for settings: MapGeneratorSettings) async -> MapGeneratorResult {
        MapGeneratorBuilder.generate(settings)
    }

    /// Saves a drafted place as Maps, one per floor, with what `fill` puts into the rooms. A place of a world gets the id its
    /// village's building opens (`MapWorldPlan.Site.placeMapId`) and that village as its parent.
    @MainActor
    public func savePlace(_ draft: MapPlaceDraft, fill: MapPlaceFill, mainMapId: UUID? = nil, parentMapId: UUID? = nil) async -> MapPlaceSaved? {
        await MapGeneratorLanguage.withAsync(code: draft.languageCode) {
            await saveGeneratedPlace(
                draft.result, fill: fill, mainMapId: mainMapId, parentMapId: parentMapId, languageCode: draft.languageCode
            )
        }
    }

    /// Files the Maps of a generated Adventure in a new Map folder named `folderName`, and the Photos of their pictures in a
    /// Photo folder of the same name, so that nothing the generator made lies loose in the lists.
    /// - Returns: the id of the new Map folder.
    @MainActor
    @discardableResult
    public func fileGeneratedMaps(_ mapIds: [UUID], photoIds: [UUID], folderName: String) async -> UUID? {
        guard !mapIds.isEmpty else { return nil }
        let folder = MapModel(id: UUID(), name: folderName, category: .folder)
        itemController.replace(model: folder, isInsert: true, forceSave: true)
        for id in mapIds { editController.addItem(itemId: id, parentId: folder.id) }
        await photoRoot.fileImportedPhotos(photoIds, folderName: folderName, minimumCount: 1)
        return folder.id
    }

    /// Gives each Photo of a generated map's picture the description and tags of its map (written by the model in the
    /// language of the Adventure): the picture is the map, a second description of the drawing would only repeat it.
    @MainActor
    public func copyDescriptions(ofMaps mapIds: [UUID]) {
        for id in mapIds {
            guard let map = itemController.itemSync(for: id), let photoId = map.photoId else { continue }
            photoRoot.setDescription(map.description, tags: map.tags, ofPhoto: photoId)
        }
    }
}

#endif
