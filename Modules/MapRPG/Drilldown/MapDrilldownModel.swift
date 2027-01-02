// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import Observation

/// Opening a map from a map: the dialog after a long press, the wizards that make a map that is not there yet, and the next
/// map of a landscape. Only the game master uses it, and every view that shows a map has its own.
@MainActor @Observable
public final class MapDrilldownModel {
    struct Choice: Identifiable, Equatable {
        var target: MapDrilldownTarget
        var mapId: UUID
        var exists: Bool
        /// The key a map linked to this spot is stored under.
        var spot: String
        var isTown = false
        /// What the hex opens into, for a closer look at it.
        var scale = MapLandscapeScale.battlefield
        /// The id of the spot belongs to a map in the trash, so the new map has another one and needs a link.
        var needsLink = false

        var id: MapDrilldownTarget { target }
    }

    /// What the dialog of a long press offers.
    struct Offer {
        var title: String
        var choices: [Choice]
        var map: MapModel
        /// Zooms to the spot instead of opening a map; `nil` where the offer came from a tap on a name.
        var focus: (@MainActor () -> Void)?
    }

    /// A spot a map of the list is being picked for.
    struct Picking: Identifiable {
        var choice: Choice
        var map: MapModel

        var id: MapDrilldownTarget { choice.target }
    }

    /// A map to go to.
    struct Request: Equatable {
        var id = UUID()
        var mapId: UUID
        /// Where the player pins go on it, as fractions of its width and height.
        var pins: [UUID: CGPoint] = [:]
        /// The part of the map to show first, where zooming led to it.
        var arrival: CGRect?
        /// Whether the game master only looks: in a game the players stay where they are.
        var isPrivate = false
        /// Whether it goes back to where the way came from.
        var isBack = false
        /// The room the party arrives in, where stairs lead: it is revealed and the player pins stand in it.
        var roomId: UUID?
        /// The map the party walks out of: the player pins arrive at the spot that leads to it.
        var leaving: UUID?
    }

    enum Failure: Equatable {
        /// The map is no longer in the library.
        case missing
        /// The picked file or picture cannot be read.
        case unreadable
        /// The landscape has a size no neighbour can be made for.
        case cannotContinue
    }

    var offer: Offer?
    var picking: Picking?
    var request: Request?
    var failure: Failure?
    /// The way to a neighbour that is in the trash, offered to be restored.
    var trashedMap: Request?
    /// The frames of the map the view shows, with the maps linked to them.
    var areas: [Area] = []
    @ObservationIgnored var areasMapId: UUID?
    /// Changes with every change of `areas`, for the 3D table.
    public var tilesRevision = 0
    /// The map the game master looks at in a game without showing it to the players.
    var peek: MapZoomArrival?
    /// A frame a picture or a PDF page is being picked for.
    var picturing: Picturing?

    /// What the running wizard saves.
    private struct Pending {
        var mapId: UUID
        var parentId: UUID
        var placement = MapLandscapePlacement()
        var pins: [UUID: CGPoint] = [:]
        /// The spot the map is made for, whose stale link it replaces.
        var spot: String?
        /// The spot that is linked to the new map, which has not the id of the spot.
        var linkSpot: String?
        /// The maps linked by hand to villages of the parent that the new map shows too.
        var sharedLinks: [String: UUID] = [:]
        var isPrivate = false
    }

    @ObservationIgnored private(set) weak var root: MapRootModel?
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
        guard let self, let pending,
              let mapId = await root?.saveSettlementMap(
                  place, texts: texts, languageCode: languageCode, mapId: pending.mapId, parentMapId: pending.parentId
              ) else { return nil }
        await finishSaving([mapId], pending)
        return mapId
    }

    @ObservationIgnored private(set) lazy var houseWizard = MapGeneratorModel { [weak self] result, languageCode in
        guard let self, let pending,
              let saved = await root?.saveGeneratedPlace(
                  result, mainMapId: pending.mapId, parentMapId: pending.parentId, languageCode: languageCode
              )
        else { return nil }
        await finishSaving([saved.mainMapId] + saved.mapIds.filter { $0 != saved.mainMapId }, pending)
        return saved.mainMapId
    }

    @ObservationIgnored private(set) lazy var landscapeWizard = MapLandscapeModel { [weak self] made in
        guard let self, let pending,
              let mapId = await root?.saveLandscapeMap(
                  made.landscape, name: made.name, description: made.description, places: made.places,
                  languageCode: made.languageCode, placement: pending.placement
              ) else { return nil }
        await finishSaving([mapId], pending)
        return mapId
    }

    /// What follows saving a map made from another one.
    private func finishSaving(_ mapIds: [UUID], _ pending: Pending) async {
        defer { refreshAreas() }
        guard let root, let mainId = mapIds.first else { return }
        // The map has the id of its spot: a link to a map that is gone is forgotten.
        if let spot = pending.linkSpot {
            await root.setLink(mainId, spot: spot, on: pending.parentId)
        } else if let spot = pending.spot {
            await root.setLink(nil, spot: spot, on: pending.parentId)
        }
        for (spot, target) in pending.sharedLinks { await root.setLink(target, spot: spot, on: mainId) }
        await root.addToWorld(mapIds, openedFrom: pending.parentId, isNew: true)
    }
#endif

    /// Whether there is a map of this id to open. One in the trash is as good as gone.
    func exists(_ mapId: UUID) async -> Bool {
        guard await isTaken(mapId) else { return false }
        return root?.itemController.itemSync(for: mapId, noGame: true)?.isHidden != true
    }

    /// Whether the library has a map of this id, the trash included: a new map must not write over it.
    func isTaken(_ mapId: UUID) async -> Bool {
        await root?.itemControllable.item(for: mapId) != nil
    }

    /// The maps linked by hand to spots of `map`, as the library has them: the map a view shows may be an older copy.
    func links(of map: MapModel) -> [String: UUID] {
        root?.storedRecord(of: map.id)?.links ?? map.generation?.links ?? [:]
    }

    // MARK: - Long press

    /// Opens the map of a room or hex, or offers to make or link one. `false` when the spot opens nothing, so the long press
    /// focuses it as before.
    ///
    /// - Parameter focus: zooms to the spot. With it the game master is always asked, and focusing is one of the answers.
    public func longPressed(_ entryId: UUID, of map: MapModel, focus: (@MainActor () -> Void)? = nil) -> Bool {
        let targets = MapDrilldown.targets(for: entryId, on: map)
        guard !targets.isEmpty else { return false }
#if os(tvOS)
        // Nothing is made here, so a spot without a map opens nothing.
        guard targets.contains(where: { hasStoredMap(for: $0, on: map) }) else { return false }
#endif
        Task {
            await makeOffer(targets, entryId: entryId, of: map, focus: focus)
        }
        return true
    }

#if os(tvOS)
    private func hasStoredMap(for target: MapDrilldownTarget, on map: MapModel) -> Bool {
        let ids = [links(of: map)[target.spot(on: map)], MapDrilldown.mapId(of: target, on: map)].compactMap { $0 }
        return ids.contains { root?.itemController.itemSync(for: $0, noGame: true)?.isHidden == false }
    }
#endif

    /// The map a spot opens: the one linked to it by hand while that exists, else the one made for it.
    func choice(of target: MapDrilldownTarget, on map: MapModel) async -> Choice {
        let spot = target.spot(on: map)
        var choice = Choice(target: target, mapId: MapDrilldown.mapId(of: target, on: map), exists: false, spot: spot)
        if let linked = links(of: map)[spot], await exists(linked) {
            choice.mapId = linked
            choice.exists = true
        } else {
            choice.exists = await exists(choice.mapId)
            if !choice.exists, await isTaken(choice.mapId) {
                choice.mapId = UUID()
                choice.needsLink = true
            }
        }
        return choice
    }

    func makeOffer(
        _ targets: [MapDrilldownTarget], entryId: UUID, of map: MapModel, focus: (@MainActor () -> Void)? = nil
    ) async {
        var choices: [Choice] = []
        var title = ""
        for target in targets {
            var choice = await choice(of: target, on: map)
            switch target {
            case .area, .frame:
                choice.scale = MapDrilldown.scale(of: map).child ?? .battlefield
                if case .frame = target { title = String(localized: "Map Tile", bundle: .module) }
            case .village, .building:
                choice.isTown = map.generation?.landscape?.villages.first { $0.entryId == target.entryId }?.isTown ?? false
                title = map.entries.first { $0.id == target.entryId }?.name ?? ""
            }
#if os(tvOS)
            guard choice.exists else { continue }
#endif
            choices.append(choice)
        }
        // With one map there and nothing else to pick from, it opens at once.
        if focus == nil, choices.count == 1, let only = choices.first, only.exists {
            request = self.request(for: only)
        } else if !choices.isEmpty {
            offer = Offer(title: title, choices: choices, map: map, focus: focus)
        }
    }

    /// Opens the map of a choice, or asks the questions of the one that makes it.
    func choose(_ choice: Choice) {
        guard let map = offer?.map else { return }
        offer = nil
        if choice.exists {
            request = self.request(for: choice)
            return
        }
#if !os(tvOS)
        pending = Pending(mapId: choice.mapId, parentId: map.id, spot: links(of: map)[choice.spot] == nil ? nil : choice.spot)
        pending?.isPrivate = choice.target.isFrame
        pending?.linkSpot = choice.needsLink ? choice.spot : nil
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
            makeCloser(area, villages: MapDrilldownSources.sharedVillages(entryId: entryId, on: map), of: choice, on: map)
        case let .frame(frame):
            if let area = MapDrilldownSources.area(frame: frame.rect, on: map) {
                makeCloser(area, villages: MapDrilldownSources.sharedVillages(frame: frame.rect, on: map), of: choice, on: map)
            } else {
                // A picture of the game master's own says nothing about its ground: the questions start open.
                pending?.placement = MapLandscapePlacement(mapId: choice.mapId, parentMapId: map.id)
                var settings = MapLandscapeSettings()
                settings.scale = choice.scale
                landscapeWizard.begin(settings: settings, origin: nil, language: language)
            }
        }
#endif
    }

#if !os(tvOS)
    /// The questions for the landscape that shows a part of another one.
    private func makeCloser(
        _ area: (settings: MapLandscapeSettings, source: MapAreaSource), villages: [MapLandscapePlacement.SharedVillage],
        of choice: Choice, on map: MapModel
    ) {
        var placement = MapLandscapePlacement(mapId: choice.mapId, parentMapId: map.id)
        placement.villages = villages
        pending?.placement = placement
        let linked = links(of: map)
        for village in villages {
            let spot = "village:\(village.anchorId.uuidString)"
            if let target = linked[spot] { pending?.sharedLinks[spot] = target }
        }
        landscapeWizard.begin(settings: area.settings, origin: .area(area.source), language: MapDrilldownSources.language(of: map))
    }

    /// The wizard saved its map.
    func created(_ mapId: UUID) {
        request = Request(mapId: mapId, pins: pending?.pins ?? [:], isPrivate: pending?.isPrivate ?? false)
        pending = nil
    }
#endif

    /// How a map that is there is opened: what a frame shows is looked at before it is shown to the players.
    func request(for choice: Choice) -> Request {
        Request(mapId: choice.mapId, isPrivate: choice.target.isFrame)
    }


    // MARK: - Linking

    /// Asks which map of the list a spot opens.
    func chooseExisting(_ choice: Choice) {
        guard let map = offer?.map else { return }
        offer = nil
        picking = Picking(choice: choice, map: map)
    }

    /// The maps that can be linked to the spot being picked for: every one but the map itself.
    func pickableMaps() -> [MapLinkChoice] {
        root?.linkableMaps().filter { $0.id != picking?.map.id } ?? []
    }

    /// Links the picked map to the spot, and opens it.
    func link(_ mapId: UUID) async {
        guard let root, let picking else { return }
        self.picking = nil
        guard await exists(mapId) else {
            failure = .missing
            return
        }
        let parentId = picking.map.id
        await root.setLink(mapId, spot: picking.choice.spot, on: parentId)
        // The way back, unless the map came from somewhere already.
        await root.updateRecord(of: mapId) { record in
            if record.parentMapId == nil { record.parentMapId = parentId }
        }
        await root.addToWorld([mapId], openedFrom: parentId, isNew: false)
        refreshAreas()
        request = Request(mapId: mapId, isPrivate: picking.choice.target.isFrame)
    }

    /// The maps linked by hand to spots of `map`, with their names.
    func linkedMaps(of map: MapModel) -> [(spot: String, name: String)] {
        links(of: map).compactMap { spot, mapId in
            root?.itemController.itemSync(for: mapId, noGame: true).map { (spot, $0.name) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func unlink(_ spot: String, from map: MapModel) async {
        await root?.setLink(nil, spot: spot, on: map.id)
        refreshAreas()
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
        // Neighbours are found by id: a new map would be written over the one in the trash.
        if await isTaken(target) {
            trashedMap = Request(mapId: target, pins: pins)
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
                guard id != map.id, await exists(id),
                      let item = await root.itemControllable.item(for: id) as? MapModel else { continue }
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

    /// Brings a map back from the trash and takes the way to it.
    func restore(_ way: Request) async {
        guard let root else { return }
        trashedMap = nil
        root.editController.restore(itemId: way.mapId, forceSave: true)
        await root.itemController.save()
        guard await exists(way.mapId) else {
            failure = .missing
            return
        }
        request = way
    }

    /// The map "back" leads to from `map`: the one the way came from, else the one it was made or first linked from.
    func parent(of map: MapModel) -> UUID? {
        root?.wayBack[map.id] ?? map.generation?.parentMapId
    }

    /// Keeps where a way led from, so that it can be taken back.
    func went(_ request: Request, from mapId: UUID?) {
        guard !request.isBack, let root, let mapId, mapId != request.mapId else { return }
        // Going to a map the way came through is going back to it: it keeps its own way back, or "Back" alternates
        // between two maps, as after going on to a neighbour and returning.
        var passed: Set<UUID> = [mapId]
        var earlier = root.wayBack[mapId]
        while let map = earlier, passed.insert(map).inserted {
            if map == request.mapId { return }
            earlier = root.wayBack[map]
        }
        root.wayBack[request.mapId] = mapId
    }

    /// Goes back to the map this one was opened from.
    func goBack(from map: MapModel) async {
        guard let parent = parent(of: map) else { return }
        if await exists(parent) {
            request = Request(mapId: parent, isBack: true)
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
        if let roomId = request.roomId ?? request.leaving.flatMap({ room(leadingTo: $0, on: game.gameItem(for: request.mapId)) }) {
            arrive(in: roomId, of: request.mapId)
        }
        share(await game.share(id: request.mapId))
    }
}
