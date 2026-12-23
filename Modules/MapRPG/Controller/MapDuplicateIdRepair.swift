// @copyright André Trettin

import CoreData
import CoreRPG
import Foundation

/// Repairs maps saved while the wall pieces of a generated or scanned place could get the same id (two rows with one
/// uuid). The next change of such a map keeps one of the two rows and deletes the other, so a wall is lost. Every device
/// derives the same new id from the old one and from where the piece is, so two devices that repair one map agree.
enum MapDuplicateIdRepair {
    /// Gives every entry that shares its uuid with another one, but lies somewhere else, an id of its own. Entries that
    /// share the uuid and the place are one entry stored twice; they are left to the next change to merge.
    static func repair(entries: [RPGMapEntry]) {
        let groups = Dictionary(grouping: entries.filter { $0.uuid != nil }) { $0.uuid! }
        for (id, rows) in groups where rows.count > 1 {
            // Sorted by place, not by row order: the order is the same on every device.
            let sorted = rows.map { (row: $0, place: place(of: $0)) }.sorted { $0.place < $1.place }
            var taken: Set<String> = [sorted[0].place]
            for item in sorted.dropFirst() where taken.insert(item.place).inserted {
                item.row.uuid = DeterministicUUID.uuid(hashing: "map-entry-repair:\(id.uuidString):\(item.place)", version: .v8)
            }
        }
    }

    /// Walls with a shared id get one of their own in the same way. The first of them keeps it.
    static func repair(walls: CRDTDataUpdate<[MapWallModel]>) -> CRDTDataUpdate<[MapWallModel]> {
        var seen = Set<UUID>()
        guard walls.wrappedValue.contains(where: { !seen.insert($0.id).inserted }) else { return walls }
        var used = Set<UUID>()
        let repaired = walls.wrappedValue.compactMap { wall -> MapWallModel? in
            if used.insert(wall.id).inserted { return wall }
            let source = "\(wall.sourceIdentifier)#\(wall.start.x),\(wall.start.y),\(wall.end.x),\(wall.end.y)"
            let id = MapWallModel.deterministicID(for: source)
            // The same wall twice (same id and same line) stays once.
            guard used.insert(id).inserted else { return nil }
            return MapWallModel(
                id: id, sourceIdentifier: source, start: wall.start, end: wall.end,
                movementRestriction: wall.movementRestriction, sightRestriction: wall.sightRestriction,
                doorType: wall.doorType, doorState: wall.doorState, minimumElevation: wall.minimumElevation,
                maximumElevation: wall.maximumElevation, levelIdentifier: wall.levelIdentifier, rawMetadata: wall.rawMetadata
            )
        }
        // The update marker stays: the repair is derived the same way everywhere and is no change to send around.
        return CRDTDataUpdate(wrappedValue: repaired, update: walls.$update)
    }

    private static func place(of entry: RPGMapEntry) -> String {
        entry.coordinateModels.sorted { $0.index < $1.index }.map { "\($0.xPos),\($0.yPos)" }.joined(separator: ";")
    }
}
