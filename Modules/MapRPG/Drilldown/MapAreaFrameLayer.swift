// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The map tiles, which open closer maps, and the drag that draws a new one. Only the game master sees them.
struct MapAreaFrameLayer: View {
    let session: MapEditorSession
    let map: MapModel
    let transform: ViewportTransform
    let interactionTransform: GestureState<ViewportTransform?>

    @Environment(MapDrilldownModel.self) private var drilldown: MapDrilldownModel?
    @AppStorage(MapTileDisplay.storageKey) private var showsTiles = true

#if os(tvOS)
    private static let hasButtons = true
#else
    private static let hasButtons = false
#endif

    var body: some View {
        if let drilldown, drilldown.areasMapId == session.mapId, session.displayMode != .player {
            // The editor's tile tool, or "Draw Map Tile" of the menu.
            let isDrawing = drilldown.isDrawingArea || session.highlightedType == .tile
            ZStack(alignment: .topLeading) {
                // What is being drawn is always seen.
                if showsTiles || isDrawing {
                    ForEach(drilldown.areas) { area in
                        MapAreaFrameView(
                            area: area,
                            shown: MapZoomSwitch.shownRect(of: area.frame.rect, content: session.mapCanvasSize, transform: transform),
                            isButton: Self.hasButtons,
                            measured: { session.tileLabelSizes[area.id] = $0 }
                        ) {
                            Task { await drilldown.openArea(area, on: map) }
                        }
                    }
                }
                if isDrawing {
                    MapAreaDrawingView { drawn in
                        let content = session.mapCanvasSize
                        let start = session.viewport.geometry.contentPoint(fromViewport: drawn.origin, transform: transform)
                        let end = session.viewport.geometry.contentPoint(
                            fromViewport: CGPoint(x: drawn.maxX, y: drawn.maxY), transform: transform
                        )
                        let rect = CGRect(
                            x: start.x / content.width, y: start.y / content.height,
                            width: (end.x - start.x) / content.width, height: (end.y - start.y) / content.height
                        )
                        Task { await drilldown.addArea(rect, on: map) }
                    }
                    // A drag draws here, so only the pinch moves the map.
                    .modifier(MapViewportGestureModifier(
                        session: session, interactionTransform: interactionTransform, isEnabled: true, pans: false
                    ))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// The outline of a tile with the name of the map behind it.
struct MapAreaFrameView: View {
    let area: MapDrilldownModel.Area
    /// Where the tile lies in the view.
    let shown: CGRect
    /// Whether the name is a button. The editor's canvas finds its taps itself (`MapTilePressModifier`).
    var isButton = true
    /// The size of a name that is no button.
    var measured: (CGSize) -> Void = { _ in }
    let open: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                .background(Color.accentColor.opacity(0.06))
                .allowsHitTesting(false)
            if MapTileDisplay.showsLabel(for: shown.size) {
                if isButton {
                    Button(action: open) {
                        MapTileNameView(area: area, showsTitle: MapTileDisplay.showsLabelTitle(for: shown.size))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .padding(MapTileDisplay.labelInset)
                } else {
                    MapTileNameView(area: area, showsTitle: MapTileDisplay.showsLabelTitle(for: shown.size))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .foregroundStyle(.white)
                        .background(Color.accentColor, in: .capsule)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { measured($0) }
                        .padding(MapTileDisplay.labelInset)
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(.default, open)
                }
            }
        }
        .frame(width: shown.width, height: shown.height, alignment: .topLeading)
        .offset(x: shown.minX, y: shown.minY)
    }
}

private struct MapTileNameView: View {
    let area: MapDrilldownModel.Area
    let showsTitle: Bool

    var body: some View {
        Group {
            if showsTitle {
                label.labelStyle(.titleAndIcon)
            } else {
                label.labelStyle(.iconOnly)
            }
        }
        .font(.caption)
        .lineLimit(1)
    }

    private var label: some View {
        Label {
            Text(verbatim: area.title)
        } icon: {
            Image(systemName: area.mapId == nil ? "plus.viewfinder" : "map")
        }
    }
}

/// Takes the drag that draws a frame, in the view's points.
struct MapAreaDrawingView: View {
    let finished: (CGRect) -> Void

    @State private var drawn: CGRect?
    /// Where the running drag started, and whether a pinch took it over: that draws nothing.
    @State private var dragStart: CGPoint?
    @State private var isPinched = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(.rect)
            if let drawn {
                Rectangle()
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .background(Color.accentColor.opacity(0.15))
                    .frame(width: drawn.width, height: drawn.height)
                    .offset(x: drawn.minX, y: drawn.minY)
                    .allowsHitTesting(false)
            }
        }
#if !os(tvOS)
        .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named(MapViewportCoordinateSpace.name))
                .onChanged { value in
                    if dragStart != value.startLocation {
                        dragStart = value.startLocation
                        isPinched = false
                    }
                    drawn = isPinched ? nil : Self.rect(from: value.startLocation, to: value.location)
                }
                .onEnded { value in
                    drawn = nil
                    dragStart = nil
                    if !isPinched {
                        finished(Self.rect(from: value.startLocation, to: value.location))
                    }
                }
        )
        .simultaneousGesture(
            MagnifyGesture().onChanged { _ in
                isPinched = true
                drawn = nil
            }
        )
#endif
    }

    private static func rect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }
}
