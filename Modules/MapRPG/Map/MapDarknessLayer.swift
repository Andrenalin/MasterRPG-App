// @copyright André Trettin

import SwiftUI

/// The dark of the flashlight mode over the 2D map, in the map's own coordinates. The game master sees it faintly, to know
/// what the players see.
struct MapDarknessLayer: View {
    let session: MapEditorSession
    let map: MapModel

    var body: some View {
        // The tile editor picks its cover from the bare picture, and the reader view shows the whole map.
        if !session.configuration.isTileEditor, session.displayMode != .reader,
           let darkness = MapDarkness(map: map, entries: session.shownEntries(of: map), pins: session.pins.mapPins) {
            MapDarknessImage(darkness: darkness, strength: session.displayMode == .player ? 1 : 0.55)
                .frame(width: session.mapCanvasSize.width, height: session.mapCanvasSize.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

extension MapEditorSession {
    /// The rooms and walls on screen: the editor's working copy has what the map does not have yet.
    func shownEntries(of map: MapModel) -> [MapEntryModel] {
        mapMode == .edit ? workingCopy?.entries ?? map.entries : map.entries
    }

    /// The pins on screen no light falls on, which a player's view leaves out.
    func unlitPinIds(of map: MapModel) -> Set<UUID> {
        let entries = shownEntries(of: map)
        let lighting = MapLighting(
            entries: entries, walls: map.walls, pins: pins.mapPins,
            canvas: CGSize(width: map.width, height: map.height), pixelsPerMeter: map.pixelsPerMeter
        )
        return Set(pins.mapPins.filter { !$0.isVisibleToPlayers(hiddenBy: entries, lighting: lighting) }.map(\.id))
    }
}

/// Painted again only when the darkness changes, not on every pan and zoom.
private struct MapDarknessImage: View {
    let darkness: MapDarkness
    let strength: Double

    var body: some View {
        if let image = darkness.image(strength: strength) {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
        }
    }
}
