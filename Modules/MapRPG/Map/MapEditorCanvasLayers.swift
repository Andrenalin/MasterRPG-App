// @copyright André Trettin

import CoreRPG
import SwiftUI

// Split out of MapEditorCanvas.swift — see CODE_AUDIT §9.13.

/// Image and the invisible interaction surface — vector/texture content that
/// scales cleanly through an ancestor `.scaleEffect`, unlike the room/fog
/// Canvas layers (see `MapRoomOverlayCanvas`).
struct MapLogicalCanvasBaseLayer: View {
    let session: MapEditorSession
    let image: AKImage
    let degrees: Double
    let interactionTransform: GestureState<ViewportTransform?>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canvasSize: CGSize { session.mapCanvasSize }

    /// The video of an animated map, in every mode but the tile editor, which picks its fog tile
    /// from the (poster) image. Until the video file is on this device the poster shows.
    private var animatedVideo: PhotoVideoSource? {
        session.configuration.isTileEditor ? nil : session.video
    }

    /// The video's sound plays in a running game only; editing and viewing a map stay silent.
    private var playsVideoSound: Bool {
        switch session.configuration.mode {
        case .gameMaster, .player: true
        case .edit, .viewer: false
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // With Reduce Motion the picture stands still; a video map is still heard.
            if animatedVideo == nil || reduceMotion {
                MapOrientedImage(image: image, degrees: degrees, canvasSize: canvasSize)
                    .allowsHitTesting(false)
            }
            if let video = animatedVideo {
                MapAnimatedVideoView(
                    source: video,
                    posterSize: image.fixedSize,
                    degrees: degrees,
                    canvasSize: canvasSize,
                    playsSound: playsVideoSound,
                    showsPicture: !reduceMotion
                )
            }

            // Keep an interaction surface in the logical canvas as well as
            // behind it. Passive drawing layers deliberately do not receive
            // hits, but their full-size containers can otherwise prevent a
            // pinch from reaching the background plane on editor surfaces.
            // Pins, room hit targets, and needles are rendered above this
            // plane and retain their higher-priority gestures.
            MapViewportInteractionPlane(
                session: session,
                interactionTransform: interactionTransform,
                surface: .content(canvasSize)
            )
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
    }
}

/// Room hit targets and ordinary pins — sits below the fog-of-war overlay so
/// fog can hide an ordinary pin whose room is unrevealed.
struct MapLogicalCanvasHitAndOrdinaryPins: View {
    let session: MapEditorSession
    let map: MapModel
    let viewportScale: CGFloat
    /// See `MapRoomHitLayer.hitCullingRect`.
    var roomHitCullingRect: CGRect = .infinite
    let interactionTransform: GestureState<ViewportTransform?>

    private var canvasSize: CGSize { session.mapCanvasSize }
    private var activeEntryId: UUID? { session.editEntries.entries.first?.id }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !session.configuration.isTileEditor {
                MapRoomHitLayer(
                    rooms: session.entries,
                    session: session,
                    isEnabled: session.roomHitTargetsAreEnabled,
                    excludingEntryId: activeEntryId,
                    visibleContentRect: roomHitCullingRect,
                    interactionTransform: interactionTransform
                )
                MapDoorHitLayer(
                    session: session,
                    isEnabled: session.doorHitTargetsAreEnabled,
                    interactionTransform: interactionTransform
                )
                MapLightHitLayer(
                    session: session,
                    map: map,
                    isEnabled: session.lightHitTargetsAreEnabled,
                    interactionTransform: interactionTransform
                )

                MapLogicalCanvasOrdinaryPins(session: session, map: map, viewportScale: viewportScale)
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
    }
}

/// The pins of the canvas, without those drawn elsewhere or left in the dark. Rays are cast to tell which are lit, so this
/// is a view of its own whose inputs stay the same while the map is panned.
///
/// In the flashlight mode the players' pins are drawn above the dark instead, and a player's view leaves out what no light
/// falls on: seen ground is dim, not dark enough to hide a monster. On a grouped map the party pin stands for the players' pins.
struct MapLogicalCanvasOrdinaryPins: View {
    let session: MapEditorSession
    let map: MapModel
    let viewportScale: CGFloat

    private var skippedPinIds: Set<UUID> {
        let isPartyShown = session.showsPartyPin(of: map)
        guard map.liftsPlayerPins || isPartyShown else { return [] }
        let players = Set(session.pins.mapPins.filter(\.isPlayer).map(\.id))
        return map.isFlashlightOn && session.displayMode == .player ? players.union(session.unlitPinIds(of: map)) : players
    }

    var body: some View {
        MapPinLayer(
            pins: session.pins,
            kind: .ordinary,
            displayMode: session.displayMode,
            mapMode: session.mapMode,
            playerPinId: session.playerPinId,
            pinScale: session.pinScale,
            viewportScale: viewportScale,
            skippedPinIds: skippedPinIds
        )
    }
}

extension MapModel {
    /// Whether the players' pins are drawn above the dark and above the names of a landscape's places.
    var liftsPlayerPins: Bool {
        isFlashlightOn || category == .landscape
    }
}

/// The players' pins in the flashlight mode, above the dark: their own light may be out, and they still have to see and move
/// their pin.
struct MapLogicalCanvasPlayerPins: View {
    let session: MapEditorSession
    let viewportScale: CGFloat
    /// Every pin that is no player's.
    let skippedPinIds: Set<UUID>

    var body: some View {
        ZStack(alignment: .topLeading) {
            MapPinLayer(
                pins: session.pins,
                kind: .ordinary,
                displayMode: session.displayMode,
                mapMode: session.mapMode,
                playerPinId: session.playerPinId,
                pinScale: session.pinScale,
                viewportScale: viewportScale,
                skippedPinIds: skippedPinIds
            )
        }
        .frame(width: session.mapCanvasSize.width, height: session.mapCanvasSize.height, alignment: .topLeading)
    }
}

/// The pointer and the pins whose photo is shared — sit above the fog-of-war overlay so they
/// stay visible even in an unrevealed room.
struct MapLogicalCanvasPointerAndPhotoSharedPins: View {
    let session: MapEditorSession
    let viewportScale: CGFloat

    private var canvasSize: CGSize { session.mapCanvasSize }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !session.configuration.isTileEditor {
                MapPinLayer(
                    pins: session.pins,
                    kind: .pointer,
                    displayMode: session.displayMode,
                    mapMode: session.mapMode,
                    playerPinId: session.playerPinId,
                    pinScale: session.pinScale,
                    viewportScale: viewportScale
                )

                MapPinLayer(
                    pins: session.pins,
                    kind: .photoShared,
                    displayMode: session.displayMode,
                    mapMode: session.mapMode,
                    playerPinId: session.playerPinId,
                    pinScale: session.pinScale,
                    viewportScale: viewportScale
                )
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
    }
}

/// The selected room's needle-editing handles (edit mode only).
struct MapLogicalCanvasNeedleLayer: View {
    let session: MapEditorSession
    let viewportScale: CGFloat

    private var canvasSize: CGSize { session.mapCanvasSize }
    private var activeEntryId: UUID? { session.editEntries.entries.first?.id }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if session.mapMode == .edit,
               session.displayMode == .master || session.displayMode == .reader,
               let entryId = activeEntryId {
                // A piece of furniture keeps the shape of its kind: it is moved and turned as a whole, not by its corners.
                if let piece = session.editEntries.entries.first, piece.isFurniture {
                    MapFurnitureHandleLayer(session: session, piece: piece, viewportScale: viewportScale)
                } else {
                    MapNeedleLayer(
                        entries: session.editEntries,
                        entryId: entryId,
                        session: session,
                        viewportScale: viewportScale
                    )
                }
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
    }
}

/// The GM boundary/dim overlay (`.base`) or the player's fog-of-war
/// (`.fog`). Unlike the layers above, this renders in viewport space and
/// applies pan/zoom inside its own `GraphicsContext` — see
/// `MapPassiveRoomCanvas`'s `viewportSize` doc comment for why that matters
/// for a large map fitted far below its native scale.
struct MapRoomOverlayCanvas: View {
    let session: MapEditorSession
    let map: MapModel
    let image: AKImage
    let degrees: Double
    let phase: MapRoomCanvasPhase
    let transform: ViewportTransform
    let viewportSize: CGSize

    private var canvasSize: CGSize { session.mapCanvasSize }
    private var activeEntryId: UUID? { session.editEntries.entries.first?.id }
    private var displayConfig: DisplayConfigModel {
        session.workingCopy?.displayConfig ?? map.displayConfig
    }

    /// In the flashlight mode the dark takes the place of the fog of rooms; a hex map keeps the fog of its cells.
    private var isFogReplaced: Bool {
        phase == .fog && map.isFlashlightOn && !map.entries.contains(where: \.isHexGrid)
    }

    var body: some View {
        if !session.configuration.isTileEditor, !isFogReplaced, phase.draws(in: session.displayMode) {
            MapPassiveRoomCanvas(
                rooms: session.entries,
                displayMode: session.displayMode,
                displayConfig: displayConfig,
                phase: phase,
                mapImage: image,
                degrees: degrees,
                canvasSize: canvasSize,
                transform: transform,
                viewportSize: viewportSize,
                excludingEntryId: activeEntryId,
                highlightedType: session.highlightedType,
                ignoresReveal: map.isFlashlightOn && !map.entries.contains(where: \.isHexGrid),
                shadesHexCells: map.hasShadedHexCells
            )
        }
    }
}

/// The currently-edited room's own boundary/fog preview (edit mode only),
/// in the same viewport-space style as `MapRoomOverlayCanvas`.
struct MapActiveRoomOverlayCanvas: View {
    let session: MapEditorSession
    let map: MapModel
    let image: AKImage
    let degrees: Double
    let transform: ViewportTransform
    let viewportSize: CGSize

    private var canvasSize: CGSize { session.mapCanvasSize }
    private var displayConfig: DisplayConfigModel {
        session.workingCopy?.displayConfig ?? map.displayConfig
    }

    var body: some View {
        if session.mapMode == .edit {
            MapActiveRoomLayer(
                rooms: session.editEntries,
                displayMode: session.displayMode,
                displayConfig: displayConfig,
                mapImage: image,
                degrees: degrees,
                canvasSize: canvasSize,
                transform: transform,
                viewportSize: viewportSize,
                shadesHexCells: map.hasShadedHexCells
            )
        }
    }
}
