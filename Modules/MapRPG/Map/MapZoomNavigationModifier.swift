// @copyright André Trettin

import CoreRPG
import SwiftUI

/// Connects the zoom of a map editor to the frames of its map: zooming into one opens its map, and a map that was reached
/// by zooming shows the same ground.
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
            .onChange(of: drilldown.areas) {
                session.updateMaximumZoom(MapZoomSwitch.maximumZoom(for: drilldown.areas.filter { $0.mapId != nil }.map(\.frame)))
            }
            .onChange(of: session.zoomEvent) { _, event in
                guard let event, let map else { return }
                drilldown.zoomed(
                    event.magnification, wasAtFit: event.wasAtFit, map: map, areas: drilldown.areas,
                    content: session.mapCanvasSize, container: session.viewport.configuration.containerSize,
                    transform: session.viewport.transform
                )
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
