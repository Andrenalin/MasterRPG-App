// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import Observation

/// Opening a map from a map: the dialog after a double tap, the wizards that make a map that is not there yet, and the next
/// map of a landscape. Only the game master uses it, and every view that shows a map has its own.
@MainActor @Observable
public final class MapDrilldownModel {
    struct Choice: Identifiable, Equatable {
        var target: MapDrilldownTarget
        var mapId: UUID
        var exists: Bool
        var isTown = false

        var id: MapDrilldownTarget { target }
    }

    /// What the dialog of a double tap offers.
    struct Offer {
        var title: String
        var choices: [Choice]
        var map: MapModel
        /// Hides the room or hex again, which a double tap on a shown one did before.
        var hide: @MainActor () -> Void
    }

    /// A map to go to.
    struct Request: Equatable {
        var id = UUID()
        var mapId: UUID
        /// Where the player pins go on it, as fractions of its width and height.
        var pins: [UUID: CGPoint] = [:]
    }

    enum Failure: Equatable {
        /// The map is no longer in the library.
        case missing
        /// The landscape has a size no neighbour can be made for.
        case cannotContinue
    }

    var offer: Offer?
    var request: Request?
    var failure: Failure?

    /// What the running wizard saves.
    private struct Pending {
        var mapId: UUID
        var parentId: UUID
        var placement = MapLandscapePlacement()
        var pins: [UUID: CGPoint] = [:]
    }

    @ObservationIgnored private weak var root: MapRootModel?
    @ObservationIgnored private var pending: Pending?

    public init(root: MapRootModel? = nil) {
        self.root = root
    }

    /// Gives the model the maps it works with, for a view that only learns them from its environment.
    func attach(root: MapRootModel) {
        self.root = root
    }

#if !os(tvOS)
    @ObservationIgnored private(set) lazy var villageWizard = MapSettlementModel { [weak self] place, texts, languageCode in
        guard let self, let pending else { return nil }
        return await root?.saveSettlementMap(
            place, texts: texts, languageCode: languageCode, mapId: pending.mapId, parentMapId: pending.parentId
        )
    }

    @ObservationIgnored private(set) lazy var houseWizard = MapGeneratorModel { [weak self] result in
        guard let self, let pending else { return nil }
        return await root?.saveGeneratedPlace(result, mainMapId: pending.mapId, parentMapId: pending.parentId)?.mainMapId
    }

    @ObservationIgnored private(set) lazy var landscapeWizard = MapLandscapeModel { [weak self] made in
        guard let self, let pending else { return nil }
        return await root?.saveLandscapeMap(
            made.landscape, name: made.name, description: made.description, places: made.places,
            languageCode: made.languageCode, placement: pending.placement
        )
    }
#endif

    private func exists(_ mapId: UUID) async -> Bool {
        await root?.itemControllable.item(for: mapId) != nil
    }

    // MARK: - Double tap

    /// Offers what a double tap on a room or hex can open. `false` when it opens nothing, so the double tap shows or hides it as
    /// before.
    public func doubleTapped(_ entryId: UUID, of map: MapModel, hide: @escaping @MainActor () -> Void) -> Bool {
        let targets = MapDrilldown.targets(for: entryId, on: map)
        guard !targets.isEmpty else { return false }
        Task {
            await makeOffer(targets, entryId: entryId, of: map, hide: hide)
        }
        return true
    }

    func makeOffer(_ targets: [MapDrilldownTarget], entryId: UUID, of map: MapModel, hide: @escaping @MainActor () -> Void) async {
        var choices: [Choice] = []
        var title = ""
        for target in targets {
            let mapId = MapDrilldown.mapId(of: target, on: map)
            var choice = Choice(target: target, mapId: mapId, exists: await exists(mapId))
            if case .area = target {} else {
                choice.isTown = map.generation?.landscape?.villages.first { $0.entryId == target.entryId }?.isTown ?? false
                title = map.entries.first { $0.id == target.entryId }?.name ?? ""
            }
#if os(tvOS)
            guard choice.exists else { continue }
#endif
            choices.append(choice)
        }
        offer = Offer(title: title, choices: choices, map: map, hide: hide)
    }

    /// Opens the map of a choice, or asks the questions of the one that makes it.
    func choose(_ choice: Choice) {
        guard let map = offer?.map else { return }
        offer = nil
        if choice.exists {
            request = Request(mapId: choice.mapId)
            return
        }
#if !os(tvOS)
        pending = Pending(mapId: choice.mapId, parentId: map.id)
        let language = MapDrilldownSources.language(of: map)
        switch choice.target {
        case let .village(entryId):
            guard let settings = MapDrilldownSources.village(entryId: entryId, on: map) else { return }
            villageWizard.begin(settings: settings, language: language)
        case let .building(entryId):
            guard let house = MapDrilldownSources.house(entryId: entryId, on: map) else { return }
            houseWizard.begin(settings: house.settings, title: house.title, story: house.story, language: language)
        case let .area(entryId, _):
            guard let area = MapDrilldownSources.area(entryId: entryId, on: map) else { return }
            pending?.placement = MapLandscapePlacement(mapId: choice.mapId, parentMapId: map.id)
            landscapeWizard.begin(settings: area.settings, origin: .area(area.source), language: language)
        }
#endif
    }

    /// The wizard saved its map.
    func created(_ mapId: UUID) {
        request = Request(mapId: mapId, pins: pending?.pins ?? [:])
        pending = nil
    }

    // MARK: - Beside and back

    /// Goes on to the next map of a landscape: the one that is there, else the questions that make it.
    func continueLandscape(toward direction: MapDirection, from map: MapModel, isGame: Bool) async {
        guard let root else { return }
        let target = MapDrilldown.mapId(toward: direction, from: map)
        let pins = isGame ? MapDrilldownSources.playerPositions(on: map, toward: direction) : [:]
        if await exists(target) {
            request = Request(mapId: target, pins: pins)
            return
        }
#if os(tvOS)
        failure = .missing
#else
        // The maps around the new one, which it has to fit.
        let tile = MapDrilldown.tile(of: map)
        var stored: [MapModel] = [map]
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                let id = MapDrilldownId.tile(
                    worldId: tile.worldId, x: tile.x + direction.offset.x + dx, y: tile.y + direction.offset.y + dy
                )
                guard id != map.id, let item = await root.itemControllable.item(for: id) as? MapModel else { continue }
                // During a game the game's copy has what the players have seen.
                stored.append(isGame ? root.gameController.liveMap(for: id) : item)
            }
        }
        guard let beside = MapDrilldownSources.beside(direction, of: map, stored: stored) else {
            failure = .cannotContinue
            return
        }
        pending = Pending(mapId: target, parentId: map.id, placement: beside.placement, pins: pins)
        landscapeWizard.begin(
            settings: beside.settings, origin: .beside(beside.source), language: MapDrilldownSources.language(of: map)
        )
#endif
    }

    /// Goes back to the map this one was opened from.
    func goBack(from map: MapModel) async {
        guard let parent = map.generation?.parentMapId else { return }
        if await exists(parent) {
            request = Request(mapId: parent)
        } else {
            failure = .missing
        }
    }

    /// Shows the requested map to everyone in the game, the player pins on their new spots.
    func openInGame(_ request: Request, share: @MainActor (NetworkCodableDataType) -> Void) async {
        guard let root else { return }
        let game = root.gameController
        guard await game.setCurrent(itemId: request.mapId) else {
            failure = .missing
            return
        }
        if !request.pins.isEmpty {
            _ = game.synchronizePlayerPins(for: request.mapId)
            let map = game.gameItem(for: request.mapId)
            for (pinId, place) in request.pins {
                _ = game.movePin(itemId: request.mapId, pinId: pinId, location: CGPoint(x: place.x * map.width, y: place.y * map.height))
            }
        }
        share(await game.share(id: request.mapId))
    }
}
