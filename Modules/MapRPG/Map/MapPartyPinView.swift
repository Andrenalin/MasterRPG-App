// @copyright André Trettin

import CoreRPG
import SwiftUI

extension MapEditorSession {
    /// Whether the players' pins of `map` are drawn as one party pin. The editor keeps them apart, so that each can be edited.
    func showsPartyPin(of map: MapModel) -> Bool {
        mapMode != .edit && !configuration.isTileEditor && map.isPartyGrouped
    }
}

/// The party pin of a grouped map: one needle whose tip stands where the players' pins are. The game master and every player
/// with a pin of their own drag it, and the players' pins come along.
struct MapPartyPinLayer: View {
    let session: MapEditorSession
    let map: MapModel
    let viewportScale: CGFloat

    /// The pin a drag moves: a player's own, else any of the party.
    private var pin: MapPinModel? {
        MapPinModel.partyPin(
            of: session.pins.mapPins,
            controlledBy: session.mapMode == .player ? session.playerPinId : nil,
            includesHidden: session.displayMode != .player && session.mapMode == .gameMaster
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if session.showsPartyPin(of: map), let pin, let node = session.pins.pinNode(for: pin.id) {
                MapPartyPinView(
                    node: node,
                    pinScale: session.pinScale,
                    canDrag: session.mapMode == .gameMaster
                        || (session.mapMode == .player && node.pin.isControlled(by: session.playerPinId)),
                    viewportScale: viewportScale
                )
            }
        }
        .frame(width: session.mapCanvasSize.width, height: session.mapCanvasSize.height, alignment: .topLeading)
    }
}

private struct MapPartyPinView: View {
    let node: MapPinNode
    let pinScale: CGFloat
    let canDrag: Bool
    let viewportScale: CGFloat

    @GestureState private var dragTranslation: CGSize = .zero

    /// VoiceOver's "Move Left/Right/Up/Down" custom actions step by this many points.
    private static let accessibilityMoveStep: CGFloat = 10

    private var headSize: CGFloat { MapPinModel.MapPinSize.normal.size.width * pinScale }
    private var needleLength: CGFloat { headSize * 0.9 }

    var body: some View {
        MapPartyNeedle(headSize: headSize, needleLength: needleLength)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Party Pin", bundle: .module))
#if !os(tvOS)
            .accessibilityAction(named: Text("Move Left", bundle: .module)) {
                move(by: CGSize(width: -Self.accessibilityMoveStep, height: 0))
            }
            .accessibilityAction(named: Text("Move Right", bundle: .module)) {
                move(by: CGSize(width: Self.accessibilityMoveStep, height: 0))
            }
            .accessibilityAction(named: Text("Move Up", bundle: .module)) {
                move(by: CGSize(width: 0, height: -Self.accessibilityMoveStep))
            }
            .accessibilityAction(named: Text("Move Down", bundle: .module)) {
                move(by: CGSize(width: 0, height: Self.accessibilityMoveStep))
            }
            .highPriorityGesture(dragGesture, including: canDrag ? .all : .none)
#endif
#if os(visionOS)
            .hoverEffect(.highlight)
#endif
            .offset(logical(dragTranslation))
            // The tip of the needle stands on the spot.
            .offset(x: node.pin.location.x - headSize / 2, y: node.pin.location.y - headSize - needleLength)
    }

#if !os(tvOS)
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(MapViewportCoordinateSpace.name))
            .updating($dragTranslation) { value, state, _ in
                state = value.translation
            }
            .onEnded { value in
                move(by: logical(value.translation))
            }
    }

    private func move(by translation: CGSize) {
        guard canDrag else { return }
        node.beginMove()
        node.move(by: translation)
    }
#endif

    private func logical(_ translation: CGSize) -> CGSize {
        let scale = viewportScale.isFinite && viewportScale > 0 ? viewportScale : 1
        return CGSize(width: translation.width / scale, height: translation.height / scale)
    }
}

/// A round head with the party on a needle, its tip at the bottom middle.
private struct MapPartyNeedle: View {
    let headSize: CGFloat
    let needleLength: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Circle()
                .fill(.red.gradient)
                .stroke(.white, lineWidth: 2)
                .overlay {
                    Image(systemName: "person.3.fill")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.white)
                        .padding(headSize * 0.18)
                }
                .frame(width: headSize, height: headSize)
            Capsule()
                .fill(.gray)
                .stroke(.black, lineWidth: 1)
                .frame(width: headSize * 0.1, height: needleLength)
        }
        .contentShape(.rect)
        .shadow(color: .black, radius: 3, x: 3, y: 3)
    }
}
