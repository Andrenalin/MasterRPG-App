// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// The part of a map a view shows when zooming brought it there, in fractions of the map's width and height.
struct MapZoomArrival: Equatable, Sendable {
    var mapId: UUID
    var visible: CGRect
}

/// When zooming leads from one map to another, and where the view arrives there. Pure.
enum MapZoomSwitch {
    /// How much of the view a frame has to fill, in its wider direction, before its map is shown.
    static let entering = 0.85
    /// How much of the view the frame fills after zooming out of its map: well below `entering`, so that it does not open
    /// again at once.
    static let leaving = 0.55
    /// How far a pinch at the widest zoom has to close before the view goes back to the wider map.
    static let pinchOut = 0.8

    /// The frame zoomed into: the smallest one that holds the middle of the view and fills most of it.
    ///
    /// - Parameter content: the size of the map in the view's own points, which `transform` scales and moves.
    static func frameEntered(
        _ frames: [MapAreaFrame], content: CGSize, container: CGSize, transform: ViewportTransform
    ) -> MapAreaFrame? {
        guard content.isValidViewportSize, container.isValidViewportSize else { return nil }
        let middle = CGPoint(x: container.width / 2, y: container.height / 2)
        return frames.filter { frame in
            let shown = shownRect(of: frame.rect, content: content, transform: transform)
            return shown.contains(middle) && max(shown.width / container.width, shown.height / container.height) >= entering
        }
        .min { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
    }

    /// Where a fraction of the map lies in the view.
    static func shownRect(of rect: CGRect, content: CGSize, transform: ViewportTransform) -> CGRect {
        CGRect(
            x: rect.minX * content.width * transform.scale + transform.offset.x,
            y: rect.minY * content.height * transform.scale + transform.offset.y,
            width: rect.width * content.width * transform.scale,
            height: rect.height * content.height * transform.scale
        )
    }

    /// The part of the closer map to show so that the same ground stays in the view: the view seen from inside the frame.
    static func arrival(
        in frame: MapAreaFrame, content: CGSize, container: CGSize, transform: ViewportTransform
    ) -> CGRect {
        let shown = shownRect(of: frame.rect, content: content, transform: transform)
        guard shown.width > 0, shown.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return CGRect(
            x: -shown.minX / shown.width, y: -shown.minY / shown.height,
            width: container.width / shown.width, height: container.height / shown.height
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
