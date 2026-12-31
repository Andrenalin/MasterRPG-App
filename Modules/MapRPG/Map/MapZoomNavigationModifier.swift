// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Connects the zoom of a map editor to the tiles of its map: pinching out at the widest view goes back to the wider map,
/// which then shows the ground it was left from.
struct MapZoomNavigationModifier: ViewModifier {
    let session: MapEditorSession
    let drilldown: MapDrilldownModel
    /// The map others can be opened from; `nil` where the view shows none.
    let map: MapModel?

    @Environment(MapRootModel.self) private var root

    func body(content: Content) -> some View {
        content
            .onChange(of: map?.id, initial: true) {
                drilldown.attach(root: root)
                drilldown.showAreas(of: map)
            }
            .onChange(of: drilldown.areas, initial: true) {
                // Small tiles can be zoomed to.
                session.updateMaximumZoom(MapZoomSwitch.maximumZoom(for: drilldown.areas.map(\.frame)))
                session.tileCount = drilldown.areas.count
            }
            // Tiles drawn elsewhere, such as in the editor's window, show here too.
            .onChange(of: map?.generation) {
                drilldown.refreshAreas()
            }
            .onChange(of: session.zoomEvent) { _, event in
                guard let event, let map else { return }
                drilldown.zoomed(event.magnification, wasAtFit: event.wasAtFit, map: map)
            }
            .onChange(of: session.appeared, initial: true) {
                showArrival()
            }
            .onChange(of: root.zoomArrival) {
                showArrival()
            }
    }

    /// Shows the part of the map that zooming led to, once the map is on screen.
    private func showArrival() {
        guard session.appeared, let arrival = root.zoomArrival, arrival.mapId == session.mapId else { return }
        root.zoomArrival = nil
        session.viewport.commit(MapZoomSwitch.transform(showing: arrival.visible, geometry: session.viewport.geometry))
    }
}
