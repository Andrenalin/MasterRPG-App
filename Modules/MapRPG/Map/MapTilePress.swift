// @copyright André Trettin

import CoreRPG
import SwiftUI

// The map tiles on the editor's canvas. Their outlines and names take no touches, so that they never take a finger from a
// pinch, however many they are: a tap on a name and a long press on a tile are found by where they lie.

extension MapEditorSession {
    /// Whether presses on the canvas can mean a tile: not for players, not while something else is pointed at or drawn.
    func answersTiles(of drilldown: MapDrilldownModel) -> Bool {
        drilldown.areasMapId == mapId && displayMode != .player && !isPointerInteractionActive && !isPencilStrokeActive
            && (mapMode != .edit || editEntries.entries.isEmpty)
    }

    /// The tile the current press lies in; `nil` where the press means something else.
    func pressedTile(of drilldown: MapDrilldownModel) -> MapDrilldownModel.Area? {
        guard let point = pressLocation, answersTiles(of: drilldown), !isPinNear(point),
              let frame = MapTileDisplay.frame(
                  at: point, among: drilldown.areas.map(\.frame), content: mapCanvasSize, transform: viewport.transform
              )
        else { return nil }
        return drilldown.areas.first { $0.id == frame.id }
    }

    /// The tile whose name lies under a tap. While the map is edited only the tile tool opens one: every other tool draws.
    func tappedTile(at point: CGPoint, of drilldown: MapDrilldownModel) -> MapDrilldownModel.Area? {
        guard answersTiles(of: drilldown), mapMode != .edit || drawingType == .tile,
              let frame = MapTileDisplay.labelledFrame(
                  at: point, among: drilldown.areas.map(\.frame), labels: tileLabelSizes, content: mapCanvasSize,
                  transform: viewport.transform
              )
        else { return nil }
        return drilldown.areas.first { $0.id == frame.id }
    }

    /// Zooms to a tile. Not animated: asked for by the dialog's "Focus", and an animation started while the dialog closes
    /// is stored but never drawn.
    func showTile(_ rect: CGRect) {
        viewport.commit(MapZoomSwitch.transform(showing: rect, geometry: viewport.geometry))
    }

    /// A pin has its own long press.
    private func isPinNear(_ point: CGPoint) -> Bool {
        pins.mapPins.contains { pin in
            let shown = viewportPoint(fromContent: pin.location)
            return hypot(shown.x - point.x, shown.y - point.y) < 30
        }
    }
}

/// Watches the presses on the canvas for the tiles, beside what the canvas does with them itself.
struct MapTilePressModifier: ViewModifier {
    let session: MapEditorSession
    let drilldown: MapDrilldownModel?
    let map: MapModel

    @AppStorage(MapTileDisplay.storageKey) private var showsTiles = true

    func body(content: Content) -> some View {
#if os(tvOS)
        content
#else
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(MapViewportCoordinateSpace.name))
                    .onChanged { session.pressLocation = $0.startLocation }
                    .onEnded { _ in session.pressLocation = nil }
            )
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .named(MapViewportCoordinateSpace.name))
                    .onEnded { value in
                        guard showsTiles, let drilldown, let area = session.tappedTile(at: value.location, of: drilldown)
                        else { return }
                        Task { await drilldown.openArea(area, on: map) }
                    }
            )
            .simultaneousGesture(
                LongPressGesture().onEnded { _ in
                    guard let drilldown, let area = session.pressedTile(of: drilldown) else { return }
                    drilldown.longPressedArea(area, on: map) { session.showTile(area.frame.rect) }
                }
            )
#endif
    }
}
