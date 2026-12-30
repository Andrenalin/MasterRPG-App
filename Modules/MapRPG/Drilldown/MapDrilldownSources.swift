// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
#if !os(tvOS)
import GeneratorRPG
#endif

/// What a map tells the wizard of a map opened from it.
@MainActor
enum MapDrilldownSources {
#if !os(tvOS)
    /// The language of the map's names, which the maps opened from it take; there are no wizards on tvOS.
    static func language(of map: MapModel) -> OutputLanguage {
        OutputLanguage.supported.first { $0.id == map.generation?.language } ?? OutputLanguage.forCurrentLocale()
    }
#endif

    /// How large the canvas of a map's landscape is, in the points its rivers and villages are given in.
    static func canvas(of map: MapModel) -> CGSize {
        map.generation?.landscape?.settings.canvasSize ?? CGSize(width: map.width, height: map.height)
    }

    /// A point of a map in the points of its canvas; they differ when the picture was resized.
    private static func onCanvas(_ point: CGPoint, of map: MapModel) -> CGPoint {
        let canvas = canvas(of: map)
        guard map.width > 0, map.height > 0 else { return point }
        return CGPoint(x: point.x * canvas.width / map.width, y: point.y * canvas.height / map.height)
    }

    private static func middle(of corners: [CGPoint]) -> CGPoint {
        let box = MapDrilldown.box(of: corners)
        return CGPoint(x: box.midX, y: box.midY)
    }

    /// The size a landscape made without a record must have had.
    static func size(of map: MapModel) -> MapLandscapeSize? {
        if let record = map.generation?.landscape { return record.settings.size }
        return MapLandscapeSize.allCases.first { size in
            var settings = MapLandscapeSettings()
            settings.size = size
            let canvas = settings.canvasSize
            return abs(canvas.width - map.width) <= 2 && abs(canvas.height - map.height) <= 2
        }
    }

    // MARK: - Village

    static func village(entryId: UUID, on map: MapModel) -> MapSettlementSettings? {
        guard let entry = map.entries.first(where: { $0.id == entryId }) else { return nil }
        let record = map.generation?.landscape
        let village = record?.villages.first { $0.entryId == entryId }
        var settings = MapSettlementSettings()
        settings.kind = village?.isTown == true ? .city : .village
        settings.size = village?.isTown == true ? .small : .medium
        settings.name = MapDrilldown.unnumbered(entry.name)
        settings.idea = entry.content
        let center = village?.center ?? onCanvas(middle(of: entry.coordinates), of: map)
        settings.water = water(near: center, on: map)
        return settings
    }

    /// A river that runs by, else a shore.
    private static func water(near point: CGPoint, on map: MapModel) -> MapSettlementWater {
        let record = map.generation?.landscape
        let reach = MapLandscapeSettings.hexWidth * 1.8
        let hasRiver = record?.courses.contains { course in
            course.kind == .water && course.points.contains { hypot($0.x - point.x, $0.y - point.y) <= reach }
        } ?? false
        if hasRiver { return .river }
        let area = MapAreaSource(
            terrain: map.terrain, water: record?.water, canvas: canvas(of: map), middle: point, hexWidth: reach * 2
        )
        // Without a record the lowest ground may be water or not.
        return record != nil && area.waterShare > 0.12 ? .coast : .none
    }

    // MARK: - House

    static func house(entryId: UUID, on map: MapModel) -> (settings: MapGeneratorSettings, title: String, story: String)? {
        guard let entry = map.entries.first(where: { $0.id == entryId }) else { return nil }
        let record = map.generation?.settlement
        let place = record?.places.first { $0.entryId == entryId }
        let kind = place.flatMap { MapSettlementPlaceKind(rawValue: $0.kind) }
        let period = record?.settings.period ?? .fantasy
        var settings = MapGeneratorSettings()
        settings.structure = .building
        settings.purpose = purpose(of: kind, in: period)
        if let kind {
            settings.roomCount = min(max(Int(kind.lot.width * kind.lot.depth / 30), 4), 16)
            settings.hasTowers = [.fortress, .keep, .manor, .temple, .wizardTower, .watchtower].contains(kind)
        } else {
            settings.roomCount = 6
            settings.hasTowers = false
        }
        settings.floors = place?.floors ?? 1
        return (settings.normalized(), MapDrilldown.unnumbered(entry.name), entry.content)
    }

    /// What the generator builds for a place of a village or city.
    static func purpose(of kind: MapSettlementPlaceKind?, in period: MapPeriod) -> MapGeneratorPurpose {
        switch period {
        case .fantasy:
            switch kind {
            case .tavern, .inn, .brewery: .tavern
            case .temple, .church, .chapel, .monastery: .temple
            case .manor, .villa, .townHall, .guildHall: .manor
            case .fortress, .keep, .watchtower, .guardHouse, .barracks, .jail: .fortress
            case .library, .wizardTower, .museum: .library
            case .thievesDen: .hideout
            case .generalStore, .bakery, .smithy, .herbalist, .butcher, .carpenter, .tannery, .cafe, .fishMarket: .shop
            default: .house
            }
        case .modern:
            switch kind {
            case .bar, .diner, .cafe, .inn, .tavern: .bar
            case .hospital: .hospital
            case .policeStation, .jail: .policeStation
            case .warehouse, .granary, .shipyard, .supermarket: .warehouse
            case .hotel, .apartmentBlock, .elderHouse, .manor, .villa, nil: .apartment
            default: .office
            }
        case .future:
            switch kind {
            case .cantina, .diner, .bar, .cafe: .cantina
            case .researchLab, .medCenter, .dataArchive, .hydroponicsDome: .researchLab
            default: .colonyHabitat
            }
        }
    }

    // MARK: - Area

    static func area(entryId: UUID, on map: MapModel) -> (settings: MapLandscapeSettings, source: MapAreaSource)? {
        guard let entry = map.entries.first(where: { $0.id == entryId }) else { return nil }
        let canvas = canvas(of: map)
        let radius = map.hexMapScale > 0 ? map.hexMapScale : MapLandscapeSettings.hexRadius
        let hexWidth = 3.0.squareRoot() * radius * (map.width > 0 ? canvas.width / map.width : 1)
        let middle = onCanvas(middle(of: entry.coordinates), of: map)
        return area(middle: middle, width: hexWidth, villages: villages(on: map, at: middle).map(\.settlement), on: map)
    }

    /// What a closer look at a frame of a generated landscape starts from; `nil` for a picture without ground.
    static func area(frame: CGRect, on map: MapModel) -> (settings: MapLandscapeSettings, source: MapAreaSource)? {
        guard map.category == .landscape, map.terrain != nil else { return nil }
        let canvas = canvas(of: map)
        let held = held(by: frame, canvas: canvas)
        return area(
            middle: CGPoint(x: held.midX, y: held.midY), width: max(held.width, held.height),
            villages: villages(on: map, in: frame).map(\.settlement), on: map
        )
    }

    private static func held(by frame: CGRect, canvas: CGSize) -> CGRect {
        CGRect(
            x: frame.minX * canvas.width, y: frame.minY * canvas.height,
            width: frame.width * canvas.width, height: frame.height * canvas.height
        )
    }

    private static func area(
        middle: CGPoint, width hexWidth: Double, villages: [MapLandscapeSettlement], on map: MapModel
    ) -> (settings: MapLandscapeSettings, source: MapAreaSource) {
        let record = map.generation?.landscape
        let canvas = canvas(of: map)
        var source = MapAreaSource(
            terrain: map.terrain, water: record?.water, canvas: canvas, middle: middle, hexWidth: hexWidth,
            courses: record?.courses ?? [], roads: record?.roads ?? []
        )
        let child = MapDrilldown.scale(of: map).child ?? .battlefield
        source.childScale = child
        source.parentName = map.name
        source.villages = villages
        var settings = MapLandscapeSettings()
        if let region = record?.settings {
            settings.kind = region.kind
            settings.look = region.look
            settings.relief = region.relief
            settings.hidesGrid = region.hidesGrid
        }
        settings.scale = child
        settings.size = child == .battlefield ? .small : .medium
        if let region = record?.settings, region.kind == .continents || region.climate != nil {
            // A part of a world takes the climate of where it lies, and the lie of the land from what is under it.
            let climate = region.climate ?? MapLandscapeBuilder.climate(at: middle, canvas: canvas, seed: region.seed)
            settings.climate = climate == .temperate ? nil : climate
            let height = map.terrain.map { canvas.width > 0 && canvas.height > 0 ? $0.level(x: middle.x / canvas.width, y: middle.y / canvas.height) : 0 } ?? 0
            settings.kind = source.waterShare > 0.3 ? .coast : (Double(height) > 0.45 ? .mountains : .hills)
        }
        // A region has rivers and settlements of its own; closer maps show what crosses the hex.
        settings.hasRivers = child == .region || !source.rivers.isEmpty
        settings.hasRoads = child == .region || !source.roads.isEmpty || (child.hasSettlements && !source.villages.isEmpty)
        return (settings, source)
    }

    /// The villages of a landscape lying over a hex, given by its middle on the canvas: the closer look at the hex has them
    /// too. A village is as large as its room, so it lies over the hexes around its own as well.
    static func villages(
        on map: MapModel, at middle: CGPoint
    ) -> [(entryId: UUID, anchorId: UUID, settlement: MapLandscapeSettlement)] {
        standing(on: map)
            .map { ($0.entryId, $0.anchorId, $0.settlement) }
            .filter { MapDrilldown.contains($0.2.outline, middle) }
    }

    /// The recorded villages whose room is still on the map: the record keeps those of deleted rooms too.
    private static func standing(on map: MapModel) -> [MapLandscapeRecord.Village] {
        let entryIds = Set(map.entries.map(\.id))
        return (map.generation?.landscape?.villages ?? []).filter { entryIds.contains($0.entryId) }
    }

    /// The villages of a landscape whose middle lies in a frame.
    static func villages(
        on map: MapModel, in frame: CGRect
    ) -> [(entryId: UUID, anchorId: UUID, settlement: MapLandscapeSettlement)] {
        let held = held(by: frame, canvas: canvas(of: map))
        return standing(on: map)
            .filter { held.contains($0.center) }
            .map { ($0.entryId, $0.anchorId, $0.settlement) }
    }

    /// The villages in a frame as the closer map of the frame shares them.
    static func sharedVillages(frame: CGRect, on map: MapModel) -> [MapLandscapePlacement.SharedVillage] {
        guard MapDrilldown.scale(of: map).child?.hasSettlements == true else { return [] }
        return shared(villages(on: map, in: frame), on: map)
    }

    private static func shared(
        _ villages: [(entryId: UUID, anchorId: UUID, settlement: MapLandscapeSettlement)], on map: MapModel
    ) -> [MapLandscapePlacement.SharedVillage] {
        villages.compactMap { village in
            guard let room = map.entries.first(where: { $0.id == village.entryId }) else { return nil }
            return MapLandscapePlacement.SharedVillage(anchorId: village.anchorId, name: room.name, content: room.content)
        }
    }

    /// The villages of the hex `entryId` as the closer map of the hex shares them: their ids, names and texts.
    static func sharedVillages(entryId: UUID, on map: MapModel) -> [MapLandscapePlacement.SharedVillage] {
        guard let entry = map.entries.first(where: { $0.id == entryId }), MapDrilldown.scale(of: map).child?.hasSettlements == true
        else { return [] }
        return shared(villages(on: map, at: onCanvas(middle(of: entry.coordinates), of: map)), on: map)
    }

    // MARK: - Beside

    /// - Parameters:
    ///   - stored: the maps that exist around the new one, `map` among them.
    /// - Returns: `nil` when the size of the landscape cannot be told.
    static func beside(
        _ direction: MapDirection, of map: MapModel, stored: [MapModel]
    ) -> (settings: MapLandscapeSettings, source: MapBesideSource, placement: MapLandscapePlacement)? {
        guard let size = size(of: map) else { return nil }
        let record = map.generation?.landscape
        let tile = MapDrilldown.tile(of: map)
        let x = tile.x + direction.offset.x
        let y = tile.y + direction.offset.y

        var settings = record?.settings ?? MapLandscapeSettings()
        settings.size = size
        if record == nil {
            settings.scale = MapDrilldown.scale(of: map)
        }
        let canvas = settings.canvasSize
        let bounds = CGRect(origin: .zero, size: canvas)
        let step = MapLandscapeInheritance.step(for: size)
        let cellStep = MapHexCell.step(for: size)

        var inheritance = MapLandscapeInheritance()
        inheritance.tileX = x
        inheritance.tileY = y
        inheritance.scaling = record?.scaling
        var placement = MapLandscapePlacement(
            mapId: MapDrilldown.mapId(toward: direction, from: map), parentMapId: map.id, worldId: tile.worldId, tileX: x, tileY: y
        )
        var anchors: Set<UUID> = []
        // The map it goes on from comes first: where two disagree, it wins.
        for source in stored.sorted(by: { first, _ in first.id == map.id }) {
            guard let terrain = source.terrain, terrain.isValid else { continue }
            let place = MapDrilldown.tile(of: source)
            let origin = CGPoint(x: Double(place.x - x) * step.width, y: Double(place.y - y) * step.height)
            let sourceRecord = source.generation?.landscape
            inheritance.patches.append(MapLandscapeInheritance.Patch(
                terrain: terrain, water: sourceRecord?.water, canvas: canvas, origin: origin,
                courses: sourceRecord?.courses ?? [], roads: sourceRecord?.roads ?? []
            ))

            let factor = CGSize(
                width: source.width > 0 ? canvas.width / source.width : 1, height: source.height > 0 ? canvas.height / source.height : 1
            )
            let villages: [(entryId: UUID, anchorId: UUID, settlement: MapLandscapeSettlement)] = if let sourceRecord {
                sourceRecord.villages.map { ($0.entryId, $0.anchorId, $0.settlement) }
            } else {
                source.entries.filter { !$0.isHexGrid && $0.roomType == .room }.map {
                    let middle = middle(of: $0.coordinates)
                    return ($0.id, $0.id, MapLandscapeSettlement(center: CGPoint(x: middle.x * factor.width, y: middle.y * factor.height), isTown: false))
                }
            }
            for village in villages {
                let center = CGPoint(x: village.settlement.center.x + origin.x, y: village.settlement.center.y + origin.y)
                guard bounds.contains(center), !anchors.contains(village.anchorId),
                      let entry = source.entries.first(where: { $0.id == village.entryId }) else { continue }
                anchors.insert(village.anchorId)
                var settlement = village.settlement
                settlement.center = center
                inheritance.settlements.append(settlement)
                placement.villages.append(.init(anchorId: village.anchorId, name: entry.name, content: entry.content))
            }

            for entry in source.entries where entry.isHexGrid && entry.isShown {
                let radius = source.hexMapScale > 0 ? source.hexMapScale : MapLandscapeSettings.hexRadius
                placement.shownHexes.insert(
                    MapHexCell(of: entry.coordinates, radius: radius)
                        .moved(columns: place.x * cellStep.columns, rows: place.y * cellStep.rows)
                )
            }
        }
        // Without settlements and roads there is nothing to share them on.
        if !settings.hasRoads {
            inheritance.settlements = []
            placement.villages = []
        }
        let source = MapBesideSource(inheritance: inheritance, settings: settings, keepsAnswers: record != nil)
        return (settings, source, placement)
    }

    /// Where the player pins of `map` stand on the next one, as fractions of its width and height.
    static func playerPositions(on map: MapModel, toward direction: MapDirection) -> [UUID: CGPoint] {
        guard let size = size(of: map) else { return [:] }
        let canvas = canvas(of: map)
        let step = MapLandscapeInheritance.step(for: size)
        let margin = MapLandscapeSettings.hexWidth / 2
        var positions: [UUID: CGPoint] = [:]
        for pin in map.mapPins where pin.isPlayer {
            let point = onCanvas(pin.location, of: map)
            let x = point.x - Double(direction.offset.x) * step.width
            let y = point.y - Double(direction.offset.y) * step.height
            positions[pin.id] = CGPoint(
                x: min(max(x, margin), canvas.width - margin) / canvas.width,
                y: min(max(y, margin), canvas.height - margin) / canvas.height
            )
        }
        return positions
    }
}
