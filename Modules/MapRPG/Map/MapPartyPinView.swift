// @copyright André Trettin

import CoreRPG
import SwiftUI

extension MapEditorSession {
    /// Whether the players' pins of `map` are drawn as one party pin. The editor keeps them apart, so that each can be edited.
    func showsPartyPin(of map: MapModel) -> Bool {
        mapMode != .edit && !configuration.isTileEditor && map.isPartyGrouped
    }

    /// Whether a drag takes the party anywhere: the game master's does, unlike a player's and that of the host of a Solo
    /// Game, who plays.
    var movesPartyFreely: Bool { mapMode == .gameMaster && actions.coMaster == nil }
}

/// The party pin of a grouped map: the party's standard, with the players around its banner, on the spot where their pins are.
/// The game master and every player with a pin of their own drag it, and the players' pins come along.
struct MapPartyPinLayer: View {
    let session: MapEditorSession
    let map: MapModel
    let viewportScale: CGFloat

    /// The pin a drag moves: a player's own, else any of the party.
    private var pin: MapPinModel? {
        MapPinModel.partyPin(
            of: session.pins.mapPins,
            controlledBy: session.mapMode == .player ? session.playerPinId : nil,
            includesHidden: includesHidden
        )
    }

    private var includesHidden: Bool {
        session.displayMode != .player && session.mapMode == .gameMaster
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if session.showsPartyPin(of: map), let pin, let node = session.pins.pinNode(for: pin.id) {
                MapPartyPinView(
                    node: node,
                    travelMap: session.movesPartyFreely ? nil : map,
                    heroes: PartyHero.party(of: session.pins.mapPins, includesHidden: includesHidden),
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
    /// The map whose unknown ground holds the party back; `nil` for a drag that goes anywhere.
    let travelMap: MapModel?
    let heroes: [PartyHero]
    let pinScale: CGFloat
    let canDrag: Bool
    let viewportScale: CGFloat

    @GestureState private var dragTranslation: CGSize = .zero

    /// VoiceOver's "Move Left/Right/Up/Down" custom actions step by this many points.
    private static let accessibilityMoveStep: CGFloat = 10

    private var unit: CGFloat { MapPinModel.MapPinSize.normal.size.width * pinScale }

    var body: some View {
        MapPartyStandard(unit: unit, heroes: heroes)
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
            // The middle of the base stands on the spot.
            .offset(
                x: node.pin.location.x - unit * PartyStandardLayout.canvas.width / 2,
                y: node.pin.location.y - unit * (PartyStandardLayout.canvas.height - PartyStandardLayout.canvasDepth)
            )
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
        let start = node.pin.location
        let target = CGPoint(x: start.x + translation.width, y: start.y + translation.height)
        let end = travelMap?.partyDestination(from: start, toward: target) ?? target
        node.beginMove()
        node.move(by: CGSize(width: end.x - start.x, height: end.y - start.y))
    }
#endif

    private func logical(_ translation: CGSize) -> CGSize {
        let scale = viewportScale.isFinite && viewportScale > 0 ? viewportScale : 1
        return CGSize(width: translation.width / scale, height: translation.height / scale)
    }
}

/// The party's standard as the 2D map draws it, in the layout's canvas. The ring pulses and the banner sways, unless the
/// viewer reduces motion.
private struct MapPartyStandard: View {
    let unit: CGFloat
    let heroes: [PartyHero]

    @Environment(MapRootModel.self) private var root
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var portraits: [UUID: PartyPortrait] = [:]

    /// The ground is seen at an angle: its circles are drawn this much flatter.
    private static let groundFlattening: CGFloat = 0.5

    private var photoStates: [PartyPhotoState] {
        heroes.compactMap(\.photoId).map { root.partyPhotoState(photoId: $0) }
    }

    /// Where the spot and the crossbar are in the canvas.
    private var spotOffset: CGFloat { PartyStandardLayout.canvasCenterHeight * unit }
    private var bannerAnchor: UnitPoint {
        UnitPoint(
            x: 0.5,
            y: 0.5 - (PartyStandardLayout.crossbarHeight - PartyStandardLayout.canvasCenterHeight) / PartyStandardLayout.canvas.height
        )
    }

    var body: some View {
        ZStack {
            PartyBaseArt(unit: unit)
                .scaleEffect(y: Self.groundFlattening)
                .offset(y: spotOffset)
            PartyRingArt(unit: unit)
                .modifier(PartyPulseModifier(isAnimated: !reduceMotion))
                .scaleEffect(y: Self.groundFlattening)
                .offset(y: spotOffset)
            PartyPoleArt(unit: unit)
            PartyBannerArt(unit: unit)
                .modifier(PartySwayModifier(isAnimated: !reduceMotion, anchor: bannerAnchor))
            PartyFiguresArt(unit: unit, heroes: heroes, portraits: portraits)
        }
        .frame(width: unit * PartyStandardLayout.canvas.width, height: unit * PartyStandardLayout.canvas.height)
        .contentShape(PartyHitShape())
        .task(id: photoStates) {
            let loaded = await root.partyPortraits(of: heroes)
            guard !Task.isCancelled else { return }
            portraits = loaded
        }
    }
}

private struct PartyPulseModifier: ViewModifier {
    let isAnimated: Bool

    func body(content: Content) -> some View {
        if isAnimated {
            content.phaseAnimator([false, true]) { ring, isWide in
                ring
                    .scaleEffect(isWide ? 1.1 : 0.96)
                    .opacity(isWide ? 0.45 : 1)
            } animation: { _ in
                .easeInOut(duration: 1.4)
            }
        } else {
            content
        }
    }
}

private struct PartySwayModifier: ViewModifier {
    let isAnimated: Bool
    let anchor: UnitPoint

    func body(content: Content) -> some View {
        if isAnimated {
            content.phaseAnimator([-1.0, 1.0]) { banner, side in
                banner.rotationEffect(.degrees(side * 2.5), anchor: anchor)
            } animation: { _ in
                .easeInOut(duration: 1.8)
            }
        } else {
            content
        }
    }
}

/// The standard itself takes touches, not the empty corners of its canvas, so that the map around it stays usable.
private struct PartyHitShape: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / PartyStandardLayout.canvas.width
        let spot = rect.maxY - PartyStandardLayout.canvasDepth * unit
        let banner = CGRect(
            x: rect.midX - unit * 0.75,
            y: spot - PartyStandardLayout.topHeight * unit,
            width: unit * 1.5,
            height: unit * 1.7
        )
        let group = CGRect(x: rect.midX - unit * 1.15, y: spot - unit, width: unit * 2.3, height: unit * 1.45)
        var path = Path(banner)
        path.addRect(group)
        return path
    }
}
