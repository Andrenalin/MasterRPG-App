// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// A map tile is a rectangle of a map that opens a closer map. The record of the map keeps it (`MapGeneratorRecord.areas`
/// and `links`), so it is no entry of the map: fog, pins and older versions know nothing of it. The editor's Draw menu and
/// the map's detail show it as the room type `MapRoomType.tile`.
public enum MapTileDisplay {
    /// The device's switch that hides the outlines and names of the tiles; they still answer a long press.
    public static let storageKey = "mapShowsTiles"
    /// How far the name sits from the upper left corner of its tile.
    static let labelInset = 4.0

    /// A tile this small on screen has no room for a name or its symbol.
    static func showsLabel(for shown: CGSize) -> Bool {
        shown.width >= 44 && shown.height >= 32
    }

    /// A narrow tile wears only the symbol.
    static func showsLabelTitle(for shown: CGSize) -> Bool {
        shown.width >= 96
    }

    /// The smallest tile under `point`, in the view's points.
    ///
    /// - Parameter content: the size of the map in the view's points, which `transform` scales and moves.
    static func frame(
        at point: CGPoint, among frames: [MapAreaFrame], content: CGSize, transform: ViewportTransform
    ) -> MapAreaFrame? {
        frames.filter { MapZoomSwitch.shownRect(of: $0.rect, content: content, transform: transform).contains(point) }
            .min { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
    }

    /// The tile whose name lies under `point`; `labels` has the size of each name that is shown.
    static func labelledFrame(
        at point: CGPoint, among frames: [MapAreaFrame], labels: [UUID: CGSize], content: CGSize, transform: ViewportTransform
    ) -> MapAreaFrame? {
        // The last one drawn lies on top.
        frames.last { frame in
            let shown = MapZoomSwitch.shownRect(of: frame.rect, content: content, transform: transform)
            guard showsLabel(for: shown.size), let size = labels[frame.id] else { return false }
            return CGRect(origin: CGPoint(x: shown.minX + labelInset, y: shown.minY + labelInset), size: size).contains(point)
        }
    }
}

/// The name of a map tile over the 3D table.
public struct MapTileLabel: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    /// The middle of the tile, in map units.
    public var point: CGPoint
    /// Whether a map is linked; else a tap offers to make or choose one.
    public var hasMap: Bool
}
