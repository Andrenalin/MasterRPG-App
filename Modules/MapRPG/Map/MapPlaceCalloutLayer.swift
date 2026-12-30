// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The names of the villages and other places of a landscape, as callouts over the 2D map like those of the 3D table. A
/// player's view has those of revealed places only. The game master taps a name to open the place's map.
struct MapPlaceCalloutLayer: View {
    let session: MapEditorSession
    let map: MapModel
    let transform: ViewportTransform
    let viewportSize: CGSize

    /// Kept, so that a pan or zoom does not search every hex of the map again.
    @State private var callouts: [MapPlaceCallout] = []

    private struct Source: Equatable {
        var entries: [MapEntryModel]
        var isLandscape: Bool
        var isGameMaster: Bool
    }

    /// The editor's working copy has what the map does not have yet.
    private var shownMap: MapModel {
        session.mapMode == .edit ? session.workingCopy ?? map : map
    }

    private var source: Source {
        Source(
            entries: shownMap.entries,
            isLandscape: shownMap.category == .landscape && !session.configuration.isTileEditor,
            isGameMaster: session.displayMode != .player
        )
    }

    /// Only the game master of a running game acts on a name; elsewhere taps go through to the map.
    private var takesTaps: Bool {
        session.mapMode == .gameMaster && session.actions.coMaster == nil
    }

    var body: some View {
        let area = CGRect(origin: .zero, size: viewportSize)
        ZStack(alignment: .topLeading) {
            ForEach(callouts) { callout in
                let above = CGPoint(x: callout.point.x, y: callout.point.y - callout.lift)
                let point = session.viewport.geometry.viewportPoint(fromContent: above, transform: transform)
                if area.contains(point) {
                    MapPlacedCallout(
                        callout: callout, point: point,
                        action: takesTaps && callout.isActionable ? { @MainActor in tapped(callout.id) } : nil
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: source, initial: true) { _, source in
            callouts = source.isLandscape ? shownMap.placeCallouts(isGameMaster: source.isGameMaster) : []
        }
    }

    /// A shown village opens its map, a hidden place is shown.
    private func tapped(_ entryId: UUID) {
        let isShown = map.entries.first { $0.id == entryId }?.isShown == true
        session.route(isShown ? .longPressRoom(entryId) : .toggleRoomVisibility(entryId))
    }
}

/// One callout, the tip of its arrow at `point`.
private struct MapPlacedCallout: View {
    let callout: MapPlaceCallout
    let point: CGPoint
    let action: (@MainActor () -> Void)?

    @State private var height: CGFloat = 0

    var body: some View {
        MapPopoverAttachment(isInteractive: action != nil) {
            MapPlaceCalloutContent(title: callout.title, isHidden: callout.isHidden, action: action)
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
