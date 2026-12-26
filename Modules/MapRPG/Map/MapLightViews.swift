// @copyright André Trettin

import CoreRPG
import SwiftUI

// The candles, torches, lamps and fires of a map: the flame on the ones that burn, and the taps that light them or put them out.

extension MapEditorSession {
    /// The lights this viewer may switch now, in the flashlight mode: the game master all of them, a player those their pin
    /// stands next to, and the host of a Solo Game, who plays, those next to a pin of the party.
    func switchableLights(of map: MapModel) -> [MapEntryModel] {
        guard !configuration.isTileEditor else { return [] }
        let viewer: MapLightViewer = switch mapMode {
        case .gameMaster where actions.coMaster == nil: displayMode == .master ? .gameMaster : .nobody
        case .gameMaster: .party
        case .player: .player(pinId: playerPinId)
        case .edit, .viewer: .nobody
        }
        return map.switchableLights(for: viewer, entries: shownEntries(of: map), pins: pins.mapPins)
    }

    /// The lights that show a flame: in a game those that burn where the viewer sees them, and every one the viewer may switch;
    /// while editing those that burn.
    fileprivate func flames(of map: MapModel) -> [MapEntryModel] {
        guard !configuration.isTileEditor, displayMode != .reader else { return [] }
        let entries = shownEntries(of: map)
        if mapMode == .edit { return entries.filter(\.isBurning) }
        guard map.isFlashlightOn else { return [] }
        let switchable = Set(switchableLights(of: map).map(\.id))
        let isPlayerView = displayMode == .player
        let lighting = MapLighting(
            entries: entries, walls: map.walls, pins: pins.mapPins,
            canvas: CGSize(width: map.width, height: map.height), pixelsPerMeter: map.pixelsPerMeter
        )
        return entries.filter { light in
            guard light.isLightSource else { return false }
            if switchable.contains(light.id) { return true }
            guard light.isBurning, let bounds = light.coordinates.bounds else { return false }
            return !isPlayerView || lighting.isLit(CGPoint(x: bounds.midX, y: bounds.midY))
        }
    }
}

/// How large the flame on a light is drawn and tapped, in map units.
@MainActor
private enum MapLightMark {
    static func side(of light: MapEntryModel, map: MapModel) -> CGFloat {
        let meter = MapLighting.meter(pixelsPerMeter: map.pixelsPerMeter, canvas: CGSize(width: map.width, height: map.height))
        let bounds = light.coordinates.bounds ?? .zero
        return min(max(max(bounds.width, bounds.height), meter * 0.6), meter)
    }
}

/// The flames over the dark, in the map's own coordinates: filled where a light burns, an outline where one that is out can be
/// lit, with a yellow ring around those a tap switches. Drawn only; the taps are `MapLightHitLayer`'s.
struct MapFlameLayer: View {
    let session: MapEditorSession
    let map: MapModel

    var body: some View {
        let lights = session.flames(of: map)
        let switchable = session.lightHitTargetsAreEnabled ? Set(session.switchableLights(of: map).map(\.id)) : []
        ZStack(alignment: .topLeading) {
            ForEach(lights, id: \.id) { light in
                if let bounds = light.coordinates.bounds {
                    MapFlameView(
                        isBurning: light.isBurning, isSwitchable: switchable.contains(light.id),
                        side: MapLightMark.side(of: light, map: map)
                    )
                        .position(x: bounds.midX, y: bounds.midY)
                }
            }
        }
        .frame(width: session.mapCanvasSize.width, height: session.mapCanvasSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct MapFlameView: View {
    let isBurning: Bool
    let isSwitchable: Bool
    let side: CGFloat

    var body: some View {
        Image(systemName: isBurning ? "flame.fill" : "flame")
            .resizable()
            .scaledToFit()
            .foregroundStyle(isBurning ? Color.orange : Color.white)
            .frame(width: side * 0.6, height: side * 0.6)
            .frame(width: side, height: side)
            .background(.black.opacity(0.55), in: .circle)
            .overlay {
                if isSwitchable {
                    Circle().stroke(.yellow, lineWidth: side * 0.12)
                }
            }
    }
}

/// Taps on the lights of the map: a tap lights one that is out and puts out one that burns.
struct MapLightHitLayer: View {
    let session: MapEditorSession
    let map: MapModel
    let isEnabled: Bool
    let interactionTransform: GestureState<ViewportTransform?>

    var body: some View {
        if isEnabled {
            ForEach(session.switchableLights(of: map), id: \.id) { light in
                MapLightHitTarget(
                    light: light, side: MapLightMark.side(of: light, map: map), session: session,
                    interactionTransform: interactionTransform
                )
            }
        }
    }
}

private struct MapLightHitTarget: View {
    let light: MapEntryModel
    let side: CGFloat
    let session: MapEditorSession
    let interactionTransform: GestureState<ViewportTransform?>

    /// Over the piece and a little around it, so that a finger finds a candle.
    private var path: Path {
        let bounds = light.coordinates.bounds ?? .zero
        let reach = side * 0.7
        return Path(ellipseIn: CGRect(x: bounds.midX - reach, y: bounds.midY - reach, width: reach * 2, height: reach * 2))
    }

    var body: some View {
        path
            .fill(.white.opacity(0.001))
            .contentShape(path)
            .onTapGesture { session.route(.toggleLight(light.id)) }
            .modifier(
                MapViewportGestureModifier(
                    session: session,
                    interactionTransform: interactionTransform,
                    isEnabled: true,
                    surface: .content(session.mapCanvasSize)
                )
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(light.furnitureKind?.title ?? LocalizedStringResource("Furniture", bundle: .module)))
            .accessibilityValue(light.isBurning ? Text("Burning", bundle: .module) : Text("Out", bundle: .module))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: light.isBurning ? Text("Put Out", bundle: .module) : Text("Light", bundle: .module)) {
                session.route(.toggleLight(light.id))
            }
    }
}
