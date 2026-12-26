// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import MapRPG
import SwiftUI

// The names of villages and other places over the 3D table, in the same popover as a dice result, and the buttons of the
// doors and lights: an attachment for each in the visionOS volume, a layer over the camera-based table. The game master
// taps a name to open the place's map; a button opens or closes its door, or lights its light or puts it out.

/// A callout as it stands on the table: a popover with the name of a place, or the button of a door or light.
private struct GameTableCalloutBody: View {
    let game: GameTableModel
    let callout: TableCallout

    var body: some View {
        switch callout.kind {
        case .place:
            game.mapRoot.viewController.tablePopoverLabel(isInteractive: callout.isTappable) {
                GameTableCalloutContent(game: game, callout: callout)
            }
        case let .door(isOpen):
            GameTableFixtureButton(
                game: game, id: callout.id, title: Text("Door", bundle: .module),
                systemImage: isOpen ? "door.left.hand.open" : "door.left.hand.closed", tint: .primary
            )
        case let .light(isBurning, furniture):
            GameTableFixtureButton(
                game: game, id: callout.id,
                title: Text(furniture?.title ?? LocalizedStringResource("Furniture", bundle: .module)),
                systemImage: isBurning ? "flame.fill" : "flame", tint: isBurning ? .orange : .primary
            )
        }
    }
}

/// The round button over a door or light. Its yellow ring is the highlight that the 2D map draws too.
private struct GameTableFixtureButton: View {
    let game: GameTableModel
    let id: UUID
    let title: Text
    let systemImage: String
    let tint: Color

#if os(visionOS)
    private static let targetSide: CGFloat = 60
#else
    private static let targetSide: CGFloat = 44
#endif

    var body: some View {
        Button {
            Task { await game.calloutTapped(id) }
        } label: {
            Label {
                title
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
            }
            .labelStyle(.iconOnly)
            .bold()
            .frame(width: Self.targetSide * 0.75, height: Self.targetSide * 0.75)
#if os(visionOS)
            .glassBackgroundEffect(in: .circle)
#else
            .background(.regularMaterial, in: .circle)
#endif
            .overlay {
                Circle().strokeBorder(.yellow, lineWidth: 2)
            }
            .frame(width: Self.targetSide, height: Self.targetSide)
            .contentShape(.circle)
#if os(visionOS)
            .contentShape(.hoverEffect, .circle)
            .hoverEffect()
#endif
        }
        .buttonStyle(.plain)
        // The fixture's volume on the table is the element VoiceOver finds, with its state.
        .accessibilityHidden(true)
    }
}

/// The content of the popover with a place's name.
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
        GameTableCalloutBody(game: game, callout: callout)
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

/// One callout, the tip of its arrow or the bottom of its button at `point`.
private struct GameTablePlacedCallout: View {
    let game: GameTableModel
    let callout: TableCallout
    let point: CGPoint

    @State private var height: CGFloat = 0

    var body: some View {
        GameTableCalloutBody(game: game, callout: callout)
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
