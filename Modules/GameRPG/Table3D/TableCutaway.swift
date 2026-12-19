// @copyright André Trettin

import Foundation
import simd

/// Which walls the 3D table lowers so that the camera sees into the building: those on the near side of the place whose faces
/// look at the camera. Pure value logic with no RealityKit dependency, so it is unit-testable on every platform.
enum TableCutaway {
    /// A wall, door or window of the building as the decision sees it, in the space of the board's structures (x and z of the
    /// meshes, which the plane of the map carries along).
    struct Piece: Equatable {
        let id: UUID
        let center: SIMD2<Float>
        /// The unit vector across the wall: the way its faces look.
        let normal: SIMD2<Float>
    }

    /// How much of its height a lowered wall keeps: a low rim that still marks the plan.
    static let loweredScale: Float = 0.1
    /// How much a face has to look at the camera (the cosine of the angle between them) for the wall to be lowered.
    static let facingThreshold: Float = 0.5
    /// The camera has to be at least this far from the middle of the building, in the board's meters; right above it, no side is
    /// the front.
    static let minimumDistance: Float = 0.02

    /// The piece of an outline, `nil` when it has none: the center of the outline and the normal of its longest side.
    static func piece(id: UUID, ring: [SIMD2<Float>]) -> Piece? {
        guard ring.count >= 3 else { return nil }
        let center = ring.reduce(SIMD2<Float>.zero, +) / Float(ring.count)
        var longest: (length: Float, direction: SIMD2<Float>) = (0, SIMD2(1, 0))
        for index in ring.indices {
            let edge = ring[(index + 1) % ring.count] - ring[index]
            let length = simd_length(edge)
            if length > longest.length { longest = (length, edge / length) }
        }
        guard longest.length > 0 else { return nil }
        return Piece(id: id, center: center, normal: SIMD2(-longest.direction.y, longest.direction.x))
    }

    /// The pieces to lower for a camera at `camera` (in the same space as the pieces). Nothing is lowered when the camera is
    /// almost above the middle of the building, or when there are no pieces.
    static func lowered(_ pieces: [Piece], camera: SIMD2<Float>) -> Set<UUID> {
        guard let middle = middle(of: pieces) else { return [] }
        let toCamera = camera - middle
        let distance = simd_length(toCamera)
        guard distance > minimumDistance else { return [] }
        let view = toCamera / distance
        var result = Set<UUID>()
        for piece in pieces {
            let isNear = simd_dot(piece.center - middle, view) > 0
            let isFacing = abs(simd_dot(piece.normal, view)) >= facingThreshold
            if isNear && isFacing { result.insert(piece.id) }
        }
        return result
    }

    /// The middle of the box around the pieces.
    static func middle(of pieces: [Piece]) -> SIMD2<Float>? {
        guard let first = pieces.first else { return nil }
        var low = first.center
        var high = first.center
        for piece in pieces {
            low = simd_min(low, piece.center)
            high = simd_max(high, piece.center)
        }
        return (low + high) / 2
    }
}
