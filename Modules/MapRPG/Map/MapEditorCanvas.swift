// @copyright André Trettin

import CoreRPG
import SwiftUI

// Split out of this file — see CODE_AUDIT §9.13:
// - MapEditorCanvasGestures.swift: viewport interaction/gesture plumbing
// - MapEditorCanvasLayers.swift: the compositing layer views
// - MapEditorCanvasPins.swift: pin-layer views

enum MapViewportCoordinateSpace {
    static let name = "MapEditorViewport"
}

struct MapEditorCanvas: View {
    let session: MapEditorSession
    let image: AKImage
    let degrees: Double
    let map: MapModel

    @GestureState private var interactionTransform: ViewportTransform?
    @State private var safeAreaInsets = EdgeInsets()

    /// In the flashlight mode the players' pins are drawn above the dark instead, and a player's view leaves out what no
    /// light falls on: seen ground is dim, not dark enough to hide a monster.
    /// On a grouped map the party pin stands for the players' pins.
    private var skippedOrdinaryPinIds: Set<UUID> {
        let isPartyShown = session.showsPartyPin(of: map)
        guard liftsPlayerPins || isPartyShown else { return [] }
        let players = Set(session.pins.mapPins.filter(\.isPlayer).map(\.id))
        return map.isFlashlightOn && session.displayMode == .player ? players.union(session.unlitPinIds(of: map)) : players
    }

    /// Whether the players' pins are drawn above the dark and above the names of a landscape's places.
    private var liftsPlayerPins: Bool {
        map.isFlashlightOn || map.category == .landscape
    }

    private var displayedTransform: ViewportTransform {
        interactionTransform ?? session.viewport.transform
    }

    /// The room/fog/active-room Canvas layers render into this — the visible
    /// viewport — rather than the (often huge) logical map size, applying
    /// pan/zoom inside their own `GraphicsContext` instead of inheriting it
    /// from an ancestor `.scaleEffect`. See `MapPassiveRoomCanvas`'s
    /// `viewportSize` doc comment for why.
    private var viewportSize: CGSize {
        session.viewport.configuration.containerSize
    }

    /// The whole window the canvas fills, including the part a sidebar covers. `viewportSize`
    /// leaves that part out, as it is only for fit, focus and menus. The map image runs under
    /// the sidebar, so the room boundary and fog layers have to as well, or the map shows
    /// uncovered between where they end and the sidebar.
    private var renderSize: CGSize {
        let measured = session.measuredContainerSize
        return measured.isFiniteAndPositive ? measured : viewportSize
    }

    var body: some View {
        // Only this transparent window plane participates in layout. The
        // logical map has a fixed (often very large) size and must not be
        // allowed to become the canvas's ideal size: doing so makes the map
        // measure itself as the viewport, produces a false fit scale of 1,
        // and prevents the user from pinching back out to the real window fit.
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                MapViewportInteractionPlane(
                    session: session,
                    interactionTransform: $interactionTransform,
                    surface: .viewport
                )
            }
            .overlay(alignment: .topLeading) {
                MapLogicalCanvasBaseLayer(
                    session: session,
                    image: image,
                    degrees: degrees,
                    interactionTransform: $interactionTransform
                )
                .modifier(MapLogicalTransformModifier(transform: displayedTransform))
            }
            .overlay(alignment: .topLeading) {
                // The floor textures of the rooms: above the picture, below the walls, the rooms and the fog.
                if !session.configuration.isTileEditor {
                    MapAnimatedTransform(transform: displayedTransform) { transform in
                        MapRoomFloorLayer(session: session, transform: transform, viewportSize: renderSize)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                // The textured walls, doors and windows: above the picture, below the rooms and the fog.
                MapAnimatedTransform(transform: displayedTransform) { transform in
                    MapStructureLayer(session: session, transform: transform, viewportSize: renderSize)
                }
            }
            .overlay(alignment: .topLeading) {
                // The doors, closed or open, in the state the game master gave them.
                if !session.configuration.isTileEditor {
                    MapAnimatedTransform(transform: displayedTransform) { transform in
                        MapDoorLayer(session: session, transform: transform, viewportSize: renderSize)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                // The GM boundary/dim overlay (.master/.reader). Rendered in
                // viewport space, not inside the scaled layer above — see
                // MapPassiveRoomCanvas.
                MapAnimatedTransform(transform: displayedTransform) { transform in
                    MapRoomOverlayCanvas(
                        session: session,
                        map: map,
                        image: image,
                        degrees: degrees,
                        phase: .base,
                        transform: transform,
                        viewportSize: renderSize
                    )
                }
            }
            .overlay(alignment: .topLeading) {
                MapLogicalCanvasHitAndOrdinaryPins(
                    session: session,
                    map: map,
                    viewportScale: displayedTransform.scale,
                    roomHitCullingRect: MapRoomHitLayer.hitCullingRect(transform: displayedTransform, viewportSize: viewportSize),
                    interactionTransform: $interactionTransform,
                    skippedPinIds: skippedOrdinaryPinIds
                )
                .modifier(MapLogicalTransformModifier(transform: displayedTransform))
            }
            .overlay(alignment: .topLeading) {
                // The player's fog-of-war. Sits above ordinary pins (hiding
                // them when their room is unrevealed) but below the pointer
                // and photo-shared pins layered in next, matching the original
                // single-ZStack ordering.
                MapAnimatedTransform(transform: displayedTransform) { transform in
                    MapRoomOverlayCanvas(
                        session: session,
                        map: map,
                        image: image,
                        degrees: degrees,
                        phase: .fog,
                        transform: transform,
                        viewportSize: renderSize
                    )
                }
            }
            .overlay(alignment: .topLeading) {
                // The dark of the flashlight mode, where the fog is: monsters in it are not seen.
                MapDarknessLayer(session: session, map: map)
                    .modifier(MapLogicalTransformModifier(transform: displayedTransform))
            }
            .overlay(alignment: .topLeading) {
                // Above the dark, so that a light one can reach shows even where no light falls.
                MapFlameLayer(session: session, map: map)
                    .modifier(MapLogicalTransformModifier(transform: displayedTransform))
            }
            .overlay(alignment: .topLeading) {
                // The names of a landscape's places: above the fog and the dark, below the players.
                MapAnimatedTransform(transform: displayedTransform) { transform in
                    MapPlaceCalloutLayer(session: session, map: map, transform: transform, viewportSize: renderSize)
                }
            }
            .overlay(alignment: .topLeading) {
                if liftsPlayerPins, !session.configuration.isTileEditor, !session.showsPartyPin(of: map) {
                    MapLogicalCanvasPlayerPins(
                        session: session,
                        viewportScale: displayedTransform.scale,
                        skippedPinIds: Set(session.pins.mapPins.filter { !$0.isPlayer }.map(\.id))
                    )
                    .modifier(MapLogicalTransformModifier(transform: displayedTransform))
                }
            }
            .overlay(alignment: .topLeading) {
                // Above the dark like the players' pins it stands for.
                MapPartyPinLayer(session: session, map: map, viewportScale: displayedTransform.scale)
                    .modifier(MapLogicalTransformModifier(transform: displayedTransform))
            }
            .overlay(alignment: .topLeading) {
                MapLogicalCanvasPointerAndPhotoSharedPins(
                    session: session,
                    viewportScale: displayedTransform.scale
                )
                .modifier(MapLogicalTransformModifier(transform: displayedTransform))
            }
            .overlay(alignment: .topLeading) {
                MapAnimatedTransform(transform: displayedTransform) { transform in
                    MapActiveRoomOverlayCanvas(
                        session: session,
                        map: map,
                        image: image,
                        degrees: degrees,
                        transform: transform,
                        viewportSize: renderSize
                    )
                }
            }
            .overlay(alignment: .topLeading) {
                MapAnimatedTransform(transform: displayedTransform) { transform in
                    MapPencilStrokeOverlay(session: session, transform: transform)
                }
            }
            .overlay(alignment: .topLeading) {
                // The frames that open closer maps, for the game master.
                if !session.configuration.isTileEditor {
                    MapAnimatedTransform(transform: displayedTransform) { transform in
                        MapAreaFrameLayer(session: session, map: map, transform: transform)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                MapLogicalCanvasNeedleLayer(
                    session: session,
                    viewportScale: displayedTransform.scale
                )
                .modifier(MapLogicalTransformModifier(transform: displayedTransform))
            }
            .overlay(alignment: .topLeading) {
                MapAnimatedTransform(transform: displayedTransform) { transform in
                    MapViewportOverlayLayer(
                        session: session,
                        image: image,
                        degrees: degrees,
                        transform: transform,
                        safeAreaInsets: safeAreaInsets
                    )
                }
                // Menus and the loupe live in viewport space and must remain above
                // every transformed map hit target, including selected needles.
                .zIndex(100)
            }
            .overlay {
                MapDisplayModeAnnouncementOverlay(session: session)
            }
            .coordinateSpace(name: MapViewportCoordinateSpace.name)
            .clipped()
            .onGeometryChange(for: MapViewportMetrics.self) { proxy in
                MapViewportMetrics(
                    size: proxy.size,
                    safeAreaInsets: proxy.safeAreaInsets
                )
            } action: { metrics in
                safeAreaInsets = metrics.safeAreaInsets
                session.updateContainerSize(metrics.size)
            }
    }
}

/// Applies the shared pan/zoom to the (non-Canvas) logical-canvas layers —
/// the same `.scaleEffect` + `.offset` pair, factored out since it now
/// applies separately to several sibling layers instead of one ZStack.
struct MapLogicalTransformModifier: ViewModifier {
    let transform: ViewportTransform

    func body(content: Content) -> some View {
        content
            .scaleEffect(transform.scale, anchor: .topLeading)
            .offset(x: transform.offset.x, y: transform.offset.y)
    }
}

/// Hands its content the viewport transform interpolated frame by frame while a transaction
/// animates it. The layers that scale with `scaleEffect` and `offset` animate on their own, but a
/// `Canvas` or a layer that places things in viewport space takes the transform as a plain value,
/// so it would jump to the end state at once while the picture is still moving: the double tap
/// zoom then showed the rooms and the fog at their final place under the animating map.
struct MapAnimatedTransform<Content: View>: View, Animatable {
    var transform: ViewportTransform
    private let content: (ViewportTransform) -> Content

    init(transform: ViewportTransform, @ViewBuilder content: @escaping (ViewportTransform) -> Content) {
        self.transform = transform
        self.content = content
    }

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(transform.scale, AnimatablePair(transform.offset.x, transform.offset.y)) }
        set {
            transform = ViewportTransform(
                scale: newValue.first,
                offset: CGPoint(x: newValue.second.first, y: newValue.second.second)
            )
        }
    }

    var body: some View {
        content(transform)
    }
}

private struct MapViewportMetrics: Equatable {
    let size: CGSize
    let safeAreaInsets: EdgeInsets
}

#Preview("Map editor canvas", traits: .mockData) {
    let image = AKImage()
    let session = MapEditorSession(
        map: .preview,
        image: image,
        photoDegrees: 0,
        containerSize: CGSize(width: 640, height: 480),
        mapMode: .gameMaster
    )

    MapEditorCanvas(
        session: session,
        image: image,
        degrees: 0,
        map: .preview
    )
    .frame(width: 640, height: 480)
}
