// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreGraphics
import Foundation
import simd

/// Where the scanned building of a map (a 3D Object) stands on the table: scaled, turned and moved so that its ground
/// footprint lies over the part of the map the scan covers, which keeps the pins and the rooms under their walls.
///
/// Pure, so it needs neither RealityKit nor TabletopKit. The model lives in meters with Y up, as RoomPlan exports it; the
/// map canvas holds the scan as `(x, z)` in pixels (`RoomScanLayout`), so the model's X is the canvas' X and its Z the
/// canvas' Y. A quarter-turned map (`MapTableProjection.isQuarterTurned`) turns the building with it.
struct TableSceneFit: Equatable {
    /// Table meters per model meter.
    var scale: Float
    /// The turn around the vertical axis, in radians (counterclockwise seen from above).
    var yaw: Float
    /// Where the model's origin goes, in the table's root space.
    var position: SIMD3<Float>

    /// The smallest side of the model's footprint (meters) that can still be fitted.
    static let minimumExtent: Float = 0.001

    /// - Parameters:
    ///   - sceneMin: the model's bounds in its own space, lower corner.
    ///   - sceneMax: the model's bounds in its own space, upper corner.
    ///   - footprint: the canvas area (pixels) the building's ground footprint covers.
    ///   - projection: how the canvas lies on the table.
    ///   - floorY: the height of the board's surface in the table's root space.
    /// - Returns: `nil` for a model without a footprint or an empty `footprint`.
    static func make(
        sceneMin: SIMD3<Float>,
        sceneMax: SIMD3<Float>,
        footprint: CGRect,
        projection: MapTableProjection,
        floorY: Float
    ) -> TableSceneFit? {
        let width = sceneMax.x - sceneMin.x
        let depth = sceneMax.z - sceneMin.z
        guard width.isFinite, depth.isFinite, width > minimumExtent, depth > minimumExtent,
              footprint.width > 0, footprint.height > 0 else { return nil }

        // Canvas pixels per model meter; the smaller of the two keeps the building inside its footprint.
        let pixelsPerMeter = min(Float(footprint.width) / width, Float(footprint.height) / depth)
        let scale = pixelsPerMeter * projection.metersPerPoint
        guard scale.isFinite, scale > 0 else { return nil }

        let yaw: Float = projection.isQuarterTurned ? -.pi / 2 : 0
        // The footprint's center on the table, and the model's footprint center and floor turned and scaled the same way.
        let target = projection.tablePosition(for: CGPoint(x: footprint.midX, y: footprint.midY))
        let centerX = (sceneMin.x + sceneMax.x) / 2 * scale
        let centerZ = (sceneMin.z + sceneMax.z) / 2 * scale
        let cosine = cos(yaw)
        let sine = sin(yaw)
        let turnedX = centerX * cosine + centerZ * sine
        let turnedZ = -centerX * sine + centerZ * cosine
        return TableSceneFit(
            scale: scale,
            yaw: yaw,
            position: SIMD3<Float>(target.x - turnedX, floorY - sceneMin.y * scale, target.z - turnedZ)
        )
    }

    /// The canvas area the scanned rooms cover: the bounds of all room outlines, or the whole canvas when there are none.
    static func footprint(of outlines: [[CGPoint]], canvas: CGSize) -> CGRect {
        let points = outlines.flatMap { $0 }
        guard let first = points.first else {
            return CGRect(origin: .zero, size: canvas)
        }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        let rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        return rect.width > 0 && rect.height > 0 ? rect : CGRect(origin: .zero, size: canvas)
    }
}
#endif
