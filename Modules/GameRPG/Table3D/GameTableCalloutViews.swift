// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import MapRPG
import SwiftUI

// The names of villages and other places over the 3D table, in the same popover as a dice result: an attachment per place in
// the visionOS volume, a layer over the camera-based table. The game master taps one to open the place's map.

/// The content of a callout.
private struct GameTableCalloutContent: View {
    let game: GameTableModel
    let callout: TableCallout

    var body: some View {
        Button {
            Task { await game.calloutTapped(callout.id) }
        } label: {
            Label {
                Text(verbatim: callout.title)
                    .lineLimit(1)
            } icon: {
                Image(systemName: callout.isHidden ? "eye.slash" : callout.isTappable ? "map" : "mappin")
                    .accessibilityHidden(true)
            }
            .font(.caption)
            .bold()
            .padding(MapPopoverLayout.contentInset)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(callout.isHidden ? 0.75 : 1)
        .accessibilityValue(callout.isHidden ? Text("Hidden from Players", bundle: .module) : Text(verbatim: ""))
        .disabled(!callout.isTappable)
    }
}

#if os(visionOS)
/// A callout as one of the table volume's per-place attachments.
@MainActor
struct GameTableCalloutAttachment: View {
    let game: GameTableModel
    let callout: TableCallout

    var body: some View {
        game.mapRoot.viewController.tablePopoverLabel(isInteractive: callout.isTappable) {
            GameTableCalloutContent(game: game, callout: callout)
        }
        .modifier(ReportsCalloutHeight(game: game, id: callout.id))
    }

    static func attachmentId(for id: UUID) -> String {
        "place-callout-\(id.uuidString)"
    }
}

private struct ReportsCalloutHeight: ViewModifier {
    let game: GameTableModel
    let id: UUID

    @Environment(\.physicalMetrics) private var physicalMetrics

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            game.calloutAnchors[id]?.attachmentHeightChanged(Float(physicalMetrics.convert(height, to: .meters)))
        }
    }
}
#else
/// The callouts over the camera-based table, in the table view's coordinate space.
@MainActor
struct GameTableCalloutLayer: View {
    let game: GameTableModel
    let viewport: GameTableViewport

    var body: some View {
        let points = game.calloutPoints
        let area = CGRect(origin: .zero, size: viewport.size)
        ZStack(alignment: .topLeading) {
            ForEach(game.callouts) { callout in
                if let point = points[callout.id], area.contains(point) {
                    GameTablePlacedCallout(game: game, callout: callout, point: point)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// One callout, the tip of its arrow at `point`.
private struct GameTablePlacedCallout: View {
    let game: GameTableModel
    let callout: TableCallout
    let point: CGPoint

    @State private var height: CGFloat = 0

    var body: some View {
        game.mapRoot.viewController.tablePopoverLabel(isInteractive: callout.isTappable) {
            GameTableCalloutContent(game: game, callout: callout)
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
#endif
#endif
