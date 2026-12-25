// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import MapRPG

/// Which walls, doors, windows and furniture of a map a viewer of the table sees: all of them for the game master. The players
/// see none in ground that is still hidden, and in the flashlight mode of a room map only what is lit or was seen before. The
/// board and the touch volumes of the doors and lights both ask it, so nothing can be touched that is not there.
@MainActor
struct TableStructureVisibility {
    /// The players' light in the flashlight mode of a room map; `nil` where no light decides.
    let light: TableStructureLight?
    private let hiddenRooms: [MapEntryModel]
    private let hiddenGround: [MapEntryModel]
    private let shownRooms: [MapEntryModel]
    private let groundTolerance: CGFloat
    private let step: CGFloat

    /// - Parameters:
    ///   - isGameMaster: whether the table is drawn as the game master sees the map.
    ///   - viewers: whose night vision and darkvision count; `nil` for every pin of the party.
    init(mapModel: MapModel, isGameMaster: Bool, viewers: Set<UUID>?) {
        let canvas = CGSize(width: mapModel.width, height: mapModel.height)
        // In the flashlight mode of a room map the players' view follows the light instead of the revealed rooms.
        let light: TableStructureLight? = !isGameMaster && mapModel.isFlashlightOn && !mapModel.entries.contains(where: \.isHexGrid)
            ? TableStructureLight(
                lighting: mapModel.lighting, memory: mapModel.flashlight, canvas: canvas,
                meter: MapLighting.meter(pixelsPerMeter: mapModel.pixelsPerMeter, canvas: canvas),
                viewers: viewers
            )
            : nil
        self.light = light
        let allShown = isGameMaster || light != nil
        // The players do not see what stands in a room that is still hidden.
        hiddenRooms = allShown ? [] : mapModel.entries.filter { $0.isRoom && !$0.isShown }
        // The players do not see the walls, doors and windows of ground they cannot see either: a wall standing alone in the dark
        // would show where the rooms are. A wall between a hidden and a shown room is the shown room's, and stays.
        hiddenGround = allShown ? [] : mapModel.entries.filter { $0.isFill || ($0.isRoom && !$0.isShown) }
        shownRooms = mapModel.entries.filter { $0.isRoom && $0.isShown }
        groundTolerance = MapStructureShape.defaultThickness(forCanvas: canvas) * 1.5
        step = (light?.meter ?? 1) * 0.5
    }

    /// Whether a wall, door, window or piece of furniture stands where the viewer has been let in.
    func isRevealed(_ entry: MapEntryModel) -> Bool {
        if !hiddenGround.isEmpty, TableHiddenStructures.isInHiddenGround(
            entry.coordinates, hidden: hiddenGround, shown: shownRooms, tolerance: groundTolerance
        ) {
            return false
        }
        guard entry.isFurniture, let middle = MapFurnitureShape.center(of: entry) else { return true }
        return !hiddenRooms.contains { $0.contains(middle) }
    }

    /// Whether the lights let the viewer see any of a solid with this outline; always outside the flashlight mode.
    func isLit(_ outline: [CGPoint]) -> Bool {
        light?.isSeen(outline, step: step) ?? true
    }
}

#endif
