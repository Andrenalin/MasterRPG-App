// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The frames of a map that open closer maps, and the drag that draws a new one. Only the game master sees them.
struct MapAreaFrameLayer: View {
    let session: MapEditorSession
    let map: MapModel
    let transform: ViewportTransform

    @Environment(MapDrilldownModel.self) private var drilldown: MapDrilldownModel?

    var body: some View {
        if let drilldown, drilldown.areasMapId == session.mapId, session.displayMode != .player {
            ZStack(alignment: .topLeading) {
                ForEach(drilldown.areas) { area in
                    MapAreaFrameView(
                        area: area,
                        shown: MapZoomSwitch.shownRect(of: area.frame.rect, content: session.mapCanvasSize, transform: transform)
                    ) {
                        Task { await drilldown.openArea(area, on: map) }
                    }
                }
                if drilldown.isDrawingArea {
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
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// The outline of a frame, with a button that names the map behind it.
struct MapAreaFrameView: View {
    let area: MapDrilldownModel.Area
    /// Where the frame lies in the view.
    let shown: CGRect
    let open: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                .background(Color.accentColor.opacity(0.06))
                .allowsHitTesting(false)
            Button(action: open) {
                Label {
                    if area.mapId == nil {
                        Text("Map Area", bundle: .module)
                    } else if area.name.isEmpty {
                        Text("Untitled", bundle: .module)
                    } else {
                        Text(verbatim: area.name)
                    }
                } icon: {
                    Image(systemName: area.mapId == nil ? "plus.viewfinder" : "map")
                }
                .font(.caption)
                .lineLimit(1)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .padding(4)
        }
        .frame(width: shown.width, height: shown.height, alignment: .topLeading)
        .offset(x: shown.minX, y: shown.minY)
    }
}

/// Takes the drag that draws a frame, in the view's points.
struct MapAreaDrawingView: View {
    let finished: (CGRect) -> Void

    @State private var drawn: CGRect?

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
                    drawn = Self.rect(from: value.startLocation, to: value.location)
                }
                .onEnded { value in
                    drawn = nil
                    finished(Self.rect(from: value.startLocation, to: value.location))
                }
        )
#endif
    }

    private static func rect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }
}
