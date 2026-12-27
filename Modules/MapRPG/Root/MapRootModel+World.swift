// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import PhotoRPG

/// A region with a village for every place of a story, so that the party can travel between them.
public struct MapWorldRequest: Sendable, Equatable {
    public struct Place: Sendable, Equatable {
        public var name: String
        public var summary: String

        public init(name: String, summary: String) {
            self.name = name
            self.summary = summary
        }
    }

    public var regionName: String
    public var regionSummary: String
    public var places: [Place]
    public var period: MapPeriod
    public var seed: UInt64
    /// The language of the names and texts ("de"); `nil` is the app's.
    public var languageCode: String?

    public init(regionName: String, regionSummary: String, places: [Place], period: MapPeriod, seed: UInt64, languageCode: String?) {
        self.regionName = regionName
        self.regionSummary = regionSummary
        self.places = places
        self.period = period
        self.seed = seed
        self.languageCode = languageCode
    }
}

/// A world laid out and named but not saved. Every id is known already, so that a story can link to its Maps.
public struct MapWorldPlan: Sendable {
    /// The village of one place.
    public struct Site: Sendable, Equatable {
        public let villageName: String
        /// The village's room on the region map.
        public let regionRoomId: UUID
        public let villageMapId: UUID
        /// The room of the village where people meet: the tavern, or what stands for it.
        public let innRoomId: UUID
        public let innName: String
        /// The building of the village the place of the story is in.
        public let placeRoomId: UUID

        /// The main Map of the place itself: the one a double tap on its building opens.
        public var placeMapId: UUID { MapDrilldownId.building(mapId: villageMapId, entryId: placeRoomId) }
    }

    public let regionMapId: UUID
    public let regionName: String
    /// One per place of the request, in its order.
    public let sites: [Site]

    let request: MapWorldRequest
    let landscape: MapLandscape
    let villages: [MapSettlement]
    let regionWords: [Int: MapPlaceWords]
    let villageTexts: [MapPlaceTexts]
}

/// The Maps of a saved world, without those of the places themselves.
public struct MapWorldSaved: Sendable, Equatable {
    /// The region first, then the villages in the order of the sites.
    public var mapIds: [UUID]
    public var mapNames: [UUID: String]
    public var photoIds: [UUID]
}

enum MapWorldBuilder {
    /// The most places a region has room for.
    static let maximumPlaces = 8

    /// Lays out the region and its villages; `nil` without places, or when no ground takes them all.
    @concurrent
    nonisolated static func plan(_ request: MapWorldRequest) async -> MapWorldPlan? {
        let places = Array(request.places.prefix(maximumPlaces))
        guard !places.isEmpty, let landscape = landscape(for: request, count: places.count) else { return nil }
        return MapGeneratorLanguage.with(code: request.languageCode) {
            var tables = MapSettlementTexts(period: request.period, seed: request.seed)
            let regionMapId = UUID()
            var sites: [MapWorldPlan.Site] = []
            var villages: [MapSettlement] = []
            var villageTexts: [MapPlaceTexts] = []
            var regionWords: [Int: MapPlaceWords] = [:]
            for (index, place) in places.enumerated() {
                let settlement = village(for: request, index: index)
                var words = tables.words(forSettlement: landscape.settlements[index].isTown)
                let regionRoomId = UUID()
                let villageMapId = MapDrilldownId.village(anchorId: regionRoomId)

                let inns: [MapSettlementPlaceKind] = [.tavern, .inn, .bar, .cantina, .diner, .cafe]
                guard let inn = settlement.places.first(where: { inns.contains($0.kind) }) ?? settlement.places.first else { continue }
                let building = settlement.places.last { $0.id != inn.id && !$0.kind.isOpen } ?? inn
                var placeWords: [Int: MapPlaceWords] = [:]
                for item in settlement.places { placeWords[item.number] = tables.words(for: item.kind) }
                let site = MapWorldPlan.Site(
                    villageName: words.name, regionRoomId: regionRoomId, villageMapId: villageMapId, innRoomId: inn.id,
                    innName: placeWords[inn.number]?.name ?? words.name, placeRoomId: building.id
                )
                placeWords[building.number] = MapPlaceWords(
                    name: place.name, host: "", people: "",
                    text: [place.summary, LinkBuilder.markdown(name: place.name, module: .map, itemId: site.placeMapId)]
                        .filter { !$0.isEmpty }.joined(separator: "\n\n")
                )
                villageTexts.append(MapPlaceTexts(title: words.name, summary: words.text, places: placeWords))
                words.text += "\n\n" + LinkBuilder.markdown(name: words.name, module: .map, itemId: villageMapId)
                regionWords[index + 1] = words
                sites.append(site)
                villages.append(settlement)
            }
            guard sites.count == places.count else { return nil }
            // What else the region has to see, after the villages of the story.
            for (index, settlement) in landscape.settlements.enumerated() where regionWords[index + 1] == nil {
                regionWords[index + 1] = settlement.landmark.map { tables.words(for: $0) } ?? tables.words(forSettlement: settlement.isTown)
            }
            return MapWorldPlan(
                regionMapId: regionMapId, regionName: request.regionName, sites: sites, request: request, landscape: landscape,
                villages: villages, regionWords: regionWords, villageTexts: villageTexts
            )
        }
    }

    /// A region with at least `count` settlements: other arrangements are tried until one has room for them.
    nonisolated private static func landscape(for request: MapWorldRequest, count: Int) -> MapLandscape? {
        var random = MapGeneratorRandom(seed: request.seed ^ 0x0A11_1A4D)
        let kind = random.pick([MapLandscapeKind.hills, .hills, .mountains, .coast]) ?? .hills
        for attempt in 0..<12 {
            var settings = MapLandscapeSettings()
            settings.kind = kind
            settings.size = count <= 3 && attempt < 4 ? .medium : .large
            settings.wantedSettlements = count
            settings.seed = request.seed &+ UInt64(attempt) &* 104_729
            var landscape = MapLandscapeBuilder.build(settings)
            guard landscape.settlements.count(where: { $0.landmark == nil }) >= count else { continue }
            // The record keeps the settings: a map laid beside this one has as many villages as any.
            landscape.settings.wantedSettlements = nil
            return landscape
        }
        return nil
    }

    nonisolated private static func village(for request: MapWorldRequest, index: Int) -> MapSettlement {
        var random = MapGeneratorRandom(seed: request.seed &+ UInt64(index) &* 7_877)
        var settings = MapSettlementSettings()
        settings.kind = .village
        settings.size = .small
        settings.period = request.period
        settings.water = random.pick([MapSettlementWater.none, .none, .river]) ?? .none
        settings.hasWall = random.pick([false, false, true]) ?? false
        settings.seed = request.seed &+ UInt64(index) &* 7_877 &+ 1
        return MapSettlementBuilder.build(settings)
    }
}

extension MapRootModel {
    /// Lays out a region with a village for every place and names it from the generator's tables. Nothing is saved.
    @MainActor
    public func planWorld(_ request: MapWorldRequest) async -> MapWorldPlan? {
        await MapWorldBuilder.plan(request)
    }

    /// Saves the region and the villages of a plan; the Maps of the places themselves are saved with `savePlace`, with the ids
    /// of their sites. `nil` when a Map could not be saved or the task was cancelled: nothing stays behind then.
    @MainActor
    public func saveWorld(_ plan: MapWorldPlan) async -> MapWorldSaved? {
        await saveWorld(plan, pictureStore: GeneratedPictureStore(
            add: { [photoRoot] data, name in await photoRoot.addPhoto(data: data, name: name) },
            remove: { [photoRoot] id in await photoRoot.editControllable.delete(itemId: id) }
        ))
    }

    /// `saveWorld` with its pictures in `pictureStore`.
    @MainActor
    func saveWorld(_ plan: MapWorldPlan, pictureStore: GeneratedPictureStore) async -> MapWorldSaved? {
        var photoIds: [UUID] = []
        let store = GeneratedPictureStore(
            add: { data, name in
                let id = await pictureStore.add(data, name)
                if let id { photoIds.append(id) }
                return id
            },
            remove: pictureStore.remove
        )
        var placement = MapLandscapePlacement()
        placement.mapId = plan.regionMapId
        placement.roomIds = plan.sites.map(\.regionRoomId)
        var saved = MapWorldSaved(mapIds: [], mapNames: [:], photoIds: [])
        let code = plan.request.languageCode
        if let regionId = await saveLandscapeMap(
            plan.landscape, name: plan.regionName, description: plan.request.regionSummary, places: plan.regionWords,
            languageCode: code, placement: placement, pictureStore: store
        ) {
            saved.mapIds.append(regionId)
            saved.mapNames[regionId] = plan.regionName
            for (index, site) in plan.sites.enumerated() {
                guard !Task.isCancelled, let id = await saveSettlementMap(
                    plan.villages[index], texts: plan.villageTexts[index], languageCode: code, mapId: site.villageMapId,
                    parentMapId: regionId, pictureStore: store
                ) else { break }
                saved.mapIds.append(id)
                saved.mapNames[id] = site.villageName
            }
        }
        saved.photoIds = photoIds
        guard saved.mapIds.count == plan.sites.count + 1 else {
            for id in saved.mapIds { await editControllable.delete(itemId: id) }
            for id in photoIds { await store.remove(id) }
            return nil
        }
        return saved
    }
}

#endif
