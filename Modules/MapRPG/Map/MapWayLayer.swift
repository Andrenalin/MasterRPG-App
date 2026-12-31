// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The buttons over the stairs and at the way out of a map, over the 2D map of a running game. Only its game master has them,
/// and not while showing the players' view.
struct MapWayLayer: View {
    let session: MapEditorSession
    let map: MapModel
    let transform: ViewportTransform
    let viewportSize: CGSize

    @Environment(MapRootModel.self) private var root
    @Environment(MapDrilldownModel.self) private var drilldown: MapDrilldownModel?

    @State private var stops: [MapWayStop] = []

    private struct Source: Equatable {
        var mapId: UUID
        var entries: [MapEntryModel]
        var isOffered: Bool
    }

    private var source: Source {
        Source(
            mapId: map.id,
            entries: map.entries,
            isOffered: session.mapMode == .gameMaster && session.displayMode != .player && session.actions.coMaster == nil
                && !session.configuration.isTileEditor
        )
    }

    var body: some View {
        let area = CGRect(origin: .zero, size: viewportSize)
        ZStack(alignment: .topLeading) {
            ForEach(stops) { stop in
                let point = session.viewport.geometry.viewportPoint(fromContent: stop.point, transform: transform)
                if area.contains(point) {
                    MapPlacedWayButtons(stop: stop, point: point) { way in
                        drilldown?.take(way, from: map)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: source, initial: true) { _, source in
            stops = source.isOffered ? root.wayStops(of: map) : []
        }
    }
}

/// The buttons of one spot, the tip of their popover at `point`.
private struct MapPlacedWayButtons: View {
    let stop: MapWayStop
    let point: CGPoint
    let action: @MainActor (MapWay) -> Void

    @State private var height: CGFloat = 0

    var body: some View {
        MapPopoverAttachment(isInteractive: true) {
            MapWayButtons(stop: stop, action: action)
        }
        .fixedSize()
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            height = newHeight
        }
        .opacity(height > 0 ? 1 : 0)
        .position(x: point.x, y: point.y - height / 2)
    }
}
