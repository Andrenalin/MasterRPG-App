// @copyright André Trettin

import CoreRPG
import Foundation

// Split out of MapModel.swift — see CODE_AUDIT §9.13.

// MARK: - Review Properties

extension MapModel {
    @MainActor public var reviewProperties: [ReviewCustomProperty] {
        [
            ReviewCustomProperty(displayName: String(localized: "Photo", bundle: .module)) { ReviewPropertyValue(photoId: ($0 as? MapModel)?.photoId) },
            ReviewCustomProperty(displayName: String(localized: "Pins", bundle: .module)) { ReviewPropertyValue(($0 as? MapModel)?.mapPins.count ?? 0) },
            ReviewCustomProperty(displayName: String(localized: "Walls", bundle: .module)) { ReviewPropertyValue(($0 as? MapModel)?.walls.count ?? 0) },
            ReviewCustomProperty(displayName: String(localized: "Pin Scale", bundle: .module)) { ReviewPropertyValue(($0 as? MapModel)?.pinScale ?? 1) },
            ReviewCustomProperty(displayName: String(localized: "Hex Scale", bundle: .module)) { ReviewPropertyValue(($0 as? MapModel)?.hexMapScale ?? 0) },
            ReviewCustomProperty(displayName: String(localized: "Rotation", bundle: .module)) { ReviewPropertyValue(($0 as? MapModel)?.degrees ?? 0) }
        ]
    }
}

// A plain conformance to the `@MainActor` protocol. See CODE_AUDIT_Edit_Save §4.1.
extension MapModel: ItemDuplicatable {
    public func duplicate() -> MapModel {
        let copyName = duplicateName(from: name)
        let copies = entries.map { $0.duplicate() }
        let copy = MapModel(id: UUID(), name: copyName, description: description, tags: tags, category: category, displayState: displayState, entries: copies, displayConfig: displayConfig, photoId: photoId, width: width, height: height, mapPins: mapPins, walls: walls, pinScale: pinScale, hexMapScale: hexMapScale, scale: scale, degrees: degrees, parentId: nil, hasRecordedDegrees: hasRecordedDegrees, sceneObjectId: sceneObjectId, pixelsPerMeter: pixelsPerMeter, terrain: terrain, flashlight: flashlight.map { MapFlashlight(isOn: $0.isOn) })
        copyRecord(to: copy, entries: copies)
        return copy
    }

    /// Gives a copy the record of this map, with the new ids of its rooms (`copies`, in the order of the originals). The
    /// maps that open from this one open from the copy too: what followed from an id of this map is written down as a link.
    @MainActor private func copyRecord(to copy: MapModel, entries copies: [MapEntryModel]) {
        let pairs = Array(zip(entries, copies))
        let newIds = Dictionary(pairs.map { ($0.0.id, $0.1.id) }, uniquingKeysWith: { first, _ in first })
        var record = generation ?? MapGeneratorRecord()
        // The copy is no member of the world's folders.
        record.world = nil
        if var landscape = record.landscape {
            for index in landscape.villages.indices {
                landscape.villages[index].entryId = newIds[landscape.villages[index].entryId] ?? landscape.villages[index].entryId
            }
            record.landscape = landscape
        }
        if var settlement = record.settlement {
            for index in settlement.places.indices {
                settlement.places[index].entryId = newIds[settlement.places[index].entryId] ?? settlement.places[index].entryId
            }
            record.settlement = settlement
        }
        var links: [String: UUID] = [:]
        for (spot, target) in generation?.links ?? [:] {
            let room = spot.hasPrefix("room:") ? UUID(uuidString: String(spot.dropFirst("room:".count))) : nil
            links[room.flatMap { newIds[$0] }.map { "room:\($0.uuidString)" } ?? spot] = target
        }
        for frame in record.areas ?? [] where links[frame.spot] == nil {
            links[frame.spot] = MapDrilldownId.id(id, frame.spot)
        }
        // What a room or hex opens depends on the record, so the copy needs it first.
        copy.generation = record
        for (original, duplicate) in pairs {
            let targets = zip(
                MapDrilldown.targets(for: original.id, on: self), MapDrilldown.targets(for: duplicate.id, on: copy)
            )
            for (target, copied) in targets {
                let spot = copied.spot(on: copy)
                if let linked = generation?.links?[target.spot(on: self)] {
                    links[spot] = linked
                } else if MapDrilldown.mapId(of: copied, on: copy) != MapDrilldown.mapId(of: target, on: self) {
                    links[spot] = MapDrilldown.mapId(of: target, on: self)
                }
            }
        }
        record.links = links.isEmpty ? nil : links
        copy.generation = record == MapGeneratorRecord() ? nil : record
    }
}

