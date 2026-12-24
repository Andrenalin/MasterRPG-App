// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)

import Foundation
import MapRPG
import simd

extension GameTableModel {
    /// The projection of the shown map, only while it is a landscape map.
    private var terrainProjection: MapTableProjection? {
        guard setup.ground != nil else { return nil }
        return MapTableProjection.make(mapModel: currentMapModel(), mapImage: currentMapImage, degrees: currentMapDegrees)
    }

    /// How high the ground of a landscape map stands above the board under a point of the table, in meters; 0 beside the
    /// map and on a flat one.
    func groundLift(at position: SIMD3<Float>) -> Float {
        guard let ground = setup.ground, let projection = terrainProjection else { return 0 }
        return Self.lift(at: position, ground: ground, projection: projection)
    }

    private static func lift(at position: SIMD3<Float>, ground: TableTerrain, projection: MapTableProjection) -> Float {
        guard abs(position.x) <= projection.planeWidth / 2, abs(position.z) <= projection.planeDepth / 2 else { return 0 }
        return Float(ground.surfaceHeight(at: projection.mapLocation(for: position))) * projection.metersPerPoint
    }

    /// The point of the board a ray from the camera meets: the ground of a landscape map, otherwise the pin plane. In the
    /// pin container's space; `nil` for a ray that does not come down to the board.
    func boardPoint(origin: SIMD3<Float>, direction: SIMD3<Float>) -> SIMD3<Float>? {
        let ground = setup.ground
        let projection = terrainProjection
        let highest: Float = if let ground, let projection {
            Float(ground.highest) * projection.metersPerPoint
        } else {
            0
        }
        return TableTerrain.intersection(
            origin: origin, direction: direction, floor: MapTableProjection.pinHeight, highest: highest
        ) { position in
            guard let ground, let projection else { return 0 }
            return Self.lift(at: position, ground: ground, projection: projection)
        }
    }
}

#endif
