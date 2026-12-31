// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// The part of a map a view shows when zooming brought it there, in fractions of the map's width and height.
struct MapZoomArrival: Equatable, Sendable {
    var mapId: UUID
    var visible: CGRect
}

/// Where zooming leads and where a view arrives, and where the map tiles lie in it. Pure.
enum MapZoomSwitch {
    /// How much of the view a tile fills, in its wider direction, after zooming out of its map.
    static let leaving = 0.55
    /// How far a pinch at the widest zoom has to close before the view goes back to the wider map.
    static let pinchOut = 0.8

    /// Where a fraction of the map lies in the view.
    static func shownRect(of rect: CGRect, content: CGSize, transform: ViewportTransform) -> CGRect {
        CGRect(
            x: rect.minX * content.width * transform.scale + transform.offset.x,
            y: rect.minY * content.height * transform.scale + transform.offset.y,
            width: rect.width * content.width * transform.scale,
            height: rect.height * content.height * transform.scale
        )
    }

    /// The part of the wider map to show after zooming out of the map of a frame: the frame with room around it.
    static func arrival(leaving frame: MapAreaFrame) -> CGRect {
        let width = frame.rect.width / leaving
        let height = frame.rect.height / leaving
        return CGRect(x: frame.rect.midX - width / 2, y: frame.rect.midY - height / 2, width: width, height: height)
    }

    /// The transform that shows `visible` of a map, its middle in the middle of the view, without empty space beside a map
    /// that could fill it. `geometry` keeps it within the zoom a view allows.
    static func transform(showing visible: CGRect, geometry: ViewportGeometry) -> ViewportTransform {
        let content = geometry.contentSize
        let container = geometry.containerSize
        guard content.isValidViewportSize, container.isValidViewportSize, visible.width > 0, visible.height > 0 else {
            return geometry.fitTransform
        }
        let scale = geometry.clampedScale(min(
            container.width / (visible.width * content.width), container.height / (visible.height * content.height)
        ))
        /// Along one side: a map longer than the view reaches both of its ends, a shorter one lies in its middle.
        func filling(_ offset: CGFloat, map: CGFloat, view: CGFloat) -> CGFloat {
            map < view ? (view - map) / 2 : min(0, max(view - map, offset))
        }
        return geometry.constrained(ViewportTransform(scale: scale, offset: CGPoint(
            x: filling(
                container.width / 2 - visible.midX * content.width * scale, map: content.width * scale, view: container.width
            ),
            y: filling(
                container.height / 2 - visible.midY * content.height * scale, map: content.height * scale, view: container.height
            )
        )))
    }

    /// How far a map has to zoom so that its smallest frame can fill the view, as a multiple of the zoom that fits.
    static func maximumZoom(for frames: [MapAreaFrame]) -> CGFloat {
        let smallest = frames.map { max($0.rect.width, $0.rect.height) }.min() ?? 1
        return min(max(8, 1.3 / max(smallest, 0.001)), 60)
    }
}
