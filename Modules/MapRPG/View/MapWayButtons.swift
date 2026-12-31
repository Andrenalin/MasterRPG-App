// @copyright André Trettin

import SwiftUI

/// The buttons of the ways that start at one spot, the same in 2D and on the 3D table.
public struct MapWayButtons: View {
    public init(stop: MapWayStop, action: @escaping @MainActor (MapWay) -> Void) {
        self.stop = stop
        self.action = action
    }

    let stop: MapWayStop
    let action: @MainActor (MapWay) -> Void

    public var body: some View {
        VStack {
            ForEach(stop.ways) { way in
                MapPlaceCalloutContent(title: way.title, isHidden: stop.isHidden, systemImage: way.systemImage) {
                    action(way)
                }
            }
        }
    }
}
