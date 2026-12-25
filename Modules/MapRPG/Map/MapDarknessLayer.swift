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
           let darkness = MapDarkness(
               map: map, entries: session.shownEntries(of: map), pins: session.pins.mapPins, viewers: session.viewersInDark
           ) {
            let strength = session.displayMode == .player ? 1 : 0.55
            // Under the dark: what is seen in it loses its color, the picture and the monsters alike.
            MapGreyImage(darkness: darkness)
                .frame(width: session.mapCanvasSize.width, height: session.mapCanvasSize.height)
                .opacity(strength)
                .blendMode(.saturation)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            MapDarknessImage(darkness: darkness, strength: strength)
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

    /// Whose night vision and darkvision this screen shows: a player's own pins. `nil`, for every pin of the party, on the game
    /// master's screen and on a screen that controls no pin, such as a second screen at the table.
    var viewersInDark: Set<UUID>? {
        guard mapMode == .player else { return nil }
        // The pins on screen, which may be dragged ahead of the map's.
        let own = pins.mapPins.filter { $0.isControlled(by: playerPinId) }
        return own.isEmpty ? nil : Set(own.map(\.id))
    }

    /// The pins on screen no light falls on and no one here sees in the dark, which a player's view leaves out.
    func unlitPinIds(of map: MapModel) -> Set<UUID> {
        let entries = shownEntries(of: map)
        let lighting = MapLighting(
            entries: entries, walls: map.walls, pins: pins.mapPins,
            canvas: CGSize(width: map.width, height: map.height), pixelsPerMeter: map.pixelsPerMeter
        )
        let viewers = viewersInDark
        return Set(pins.mapPins.filter { !$0.isVisibleToPlayers(hiddenBy: entries, lighting: lighting, viewers: viewers) }.map(\.id))
    }
}

/// The ground seen in the dark, to be laid over the map so that it takes the color away.
private struct MapGreyImage: View {
    let darkness: MapDarkness

    var body: some View {
        if let image = darkness.greyImage() {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
        }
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
