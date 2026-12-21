// @copyright André Trettin

import CoreGraphics
import Foundation
import simd

/// The geometry of a wall, door or window standing on the 3D table: its outline raised to a height. Pure, so it is tested on
/// iOS; `Board` turns the parts into RealityKit meshes.
///
/// The top and, for an entry without a texture, the faces take their look from the board's texture: every vertex gets the
/// coordinates of its spot seen from above, so the photo underneath shows on the top and runs down the faces. A texture
/// picked for the entry replaces that on the faces only, tiled along each of them.
struct TableStructureMesh: Equatable {
    struct Part: Equatable {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var coordinates: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        var isEmpty: Bool { indices.isEmpty }
    }

    /// The top and, without a texture, the faces: texture coordinates of the board texture.
    var board = Part()
    /// The faces with the entry's own texture. Empty without one.
    var faces = Part()

    /// The most tiles one face is cut into. A longer face is covered by one stretched picture instead.
    static let maximumTilesPerFace = 256

    /// Where the standing outline of an image plane sits in its texture: the texture coordinates of a point on the plane.
    struct BoardCoordinates: Equatable {
        let width: Float
        let depth: Float
        /// The vertical texture coordinate of the plane's far edge (z = -depth / 2), where the picture's top row lies: 0 or 1.
        let topV: Float
        /// A spot of the plane (x and z, meters) whose colour every point of the piece takes: a piece of wall around a door or
        /// window is the colour of the wall next to it, not of the opening it stands over, and not a strip of the picture
        /// beside it either, which would carry other windows and doors over. `nil` reads the picture in place.
        var fixedPoint: SIMD2<Float>?

        func coordinates(x: Float, z: Float) -> SIMD2<Float> {
            let spot = fixedPoint ?? SIMD2<Float>(x, z)
            let along = spot.y / depth + 0.5
            return SIMD2<Float>(spot.x / width + 0.5, topV == 0 ? along : 1 - along)
        }
    }

    /// - Parameters:
    ///   - ring: the outline in the image plane's own space (x and z, meters), as the entry stores it.
    ///   - height: how high the shape stands above the plane, meters.
    ///   - base: how high above the plane the shape starts, meters: a window's sill, or the wall above a door. 0 stands on the plane.
    ///   - board: how the plane's texture covers the plane.
    ///   - faceTextureAspect: the picked texture's width over its height, `nil` without one.
    ///   - faceTextureHeight: how high one picture is when the shape is a part of a higher wall, `nil` for a picture as high as the face.
    ///   - faceTextureSide: how high one picture is in meters, for a texture of the app that has a real size: the picture then repeats
    ///     up the face too, from the plane, instead of covering the face's height. `nil` for a picture as high as the face.
    /// - Returns: `nil` for an outline without area or a height of nothing.
    static func make(
        ring: [SIMD2<Float>],
        height: Float,
        base: Float = 0,
        board: BoardCoordinates,
        faceTextureAspect: Float?,
        faceTextureHeight: Float? = nil,
        faceTextureSide: Float? = nil
    ) -> TableStructureMesh? {
        guard height.isFinite, base.isFinite, base >= 0, height > base, board.width > 0, board.depth > 0 else { return nil }
        let points = ring.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
        guard let top = PolygonTriangulation.triangles(of: points) else { return nil }
        var mesh = TableStructureMesh()

        // The top.
        let topCorners = top.points.map { SIMD3<Float>(Float($0.x), height, Float($0.y)) }
        let topBase = UInt32(mesh.board.positions.count)
        for corner in topCorners {
            mesh.board.positions.append(corner)
            mesh.board.normals.append(SIMD3<Float>(0, 1, 0))
            mesh.board.coordinates.append(board.coordinates(x: corner.x, z: corner.z))
        }
        for triangle in top.triangles where triangle.count == 3 {
            mesh.board.indices.append(contentsOf: oriented(triangle.map { topBase + UInt32($0) }, in: topCorners, base: topBase, facing: SIMD3<Float>(0, 1, 0)))
        }

        // The underside of a shape that does not stand on the plane: seen from the opening below it.
        if base > 0 {
            let bottomCorners = top.points.map { SIMD3<Float>(Float($0.x), base, Float($0.y)) }
            let bottomBase = UInt32(mesh.board.positions.count)
            for corner in bottomCorners {
                mesh.board.positions.append(corner)
                mesh.board.normals.append(SIMD3<Float>(0, -1, 0))
                mesh.board.coordinates.append(board.coordinates(x: corner.x, z: corner.z))
            }
            for triangle in top.triangles where triangle.count == 3 {
                mesh.board.indices.append(contentsOf: oriented(triangle.map { bottomBase + UInt32($0) }, in: bottomCorners, base: bottomBase, facing: SIMD3<Float>(0, -1, 0)))
            }
        }

        // The faces: one quad per side of the outline, facing out of the shape.
        let cleaned = top.points.map { SIMD2<Float>(Float($0.x), Float($0.y)) }
        guard abs(signedArea(cleaned)) > 0.000_000_1 else { return nil }
        let isClockwise = signedArea(cleaned) < 0
        for index in cleaned.indices {
            let start = cleaned[index]
            let end = cleaned[(index + 1) % cleaned.count]
            let length = simd_distance(start, end)
            guard length > 0 else { continue }
            let direction = (end - start) / length
            // Out of the shape: right of the direction for a counter-clockwise ring (in x, z), left for a clockwise one.
            let outward = isClockwise ? SIMD2<Float>(-direction.y, direction.x) : SIMD2<Float>(direction.y, -direction.x)
            let normal = SIMD3<Float>(outward.x, 0, outward.y)
            if let aspect = faceTextureAspect, aspect.isFinite, aspect > 0 {
                mesh.faces.addFace(
                    from: start, to: end, base: base, height: height, normal: normal, aspect: aspect, topV: board.topV,
                    pictureHeight: faceTextureHeight, pictureSide: faceTextureSide
                )
            } else {
                mesh.board.addFace(from: start, to: end, base: base, height: height, normal: normal, board: board)
            }
        }
        return mesh.board.isEmpty ? nil : mesh
    }

    /// The triangle with the winding that faces `normal` (counter-clockwise seen from the side it points to).
    private static func oriented(_ triangle: [UInt32], in corners: [SIMD3<Float>], base: UInt32, facing normal: SIMD3<Float>) -> [UInt32] {
        let a = corners[Int(triangle[0] - base)]
        let b = corners[Int(triangle[1] - base)]
        let c = corners[Int(triangle[2] - base)]
        let facing = simd_dot(simd_cross(b - a, c - a), normal)
        return facing >= 0 ? triangle : [triangle[0], triangle[2], triangle[1]]
    }

    private static func signedArea(_ ring: [SIMD2<Float>]) -> Float {
        var sum: Float = 0
        for index in ring.indices {
            let current = ring[index]
            let next = ring[(index + 1) % ring.count]
            sum += current.x * next.y - next.x * current.y
        }
        return sum / 2
    }
}

private extension TableStructureMesh.Part {
    /// A quad from `start` to `end` (x, z) standing on the plane, facing `normal`.
    private mutating func appendQuad(
        _ corners: [SIMD3<Float>],
        coordinates quadCoordinates: [SIMD2<Float>],
        normal: SIMD3<Float>
    ) {
        let base = UInt32(positions.count)
        positions.append(contentsOf: corners)
        normals.append(contentsOf: [normal, normal, normal, normal])
        coordinates.append(contentsOf: quadCoordinates)
        // The corners run bottom start, bottom end, top end, top start.
        let facing = simd_dot(simd_cross(corners[1] - corners[0], corners[2] - corners[0]), normal)
        if facing >= 0 {
            indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
        } else {
            indices.append(contentsOf: [base, base + 2, base + 1, base, base + 3, base + 2])
        }
    }

    /// A face that takes the board's texture: seen from above, so the photo underneath runs down it.
    mutating func addFace(
        from start: SIMD2<Float>,
        to end: SIMD2<Float>,
        base: Float,
        height: Float,
        normal: SIMD3<Float>,
        board: TableStructureMesh.BoardCoordinates
    ) {
        let corners = [
            SIMD3<Float>(start.x, base, start.y), SIMD3<Float>(end.x, base, end.y),
            SIMD3<Float>(end.x, height, end.y), SIMD3<Float>(start.x, height, start.y)
        ]
        appendQuad(
            corners,
            coordinates: corners.map { board.coordinates(x: $0.x, z: $0.z) },
            normal: normal
        )
    }

    /// The most rows of pictures a face is cut into when its pictures have a real size.
    static let maximumRowsPerFace = 64

    /// A face whose pictures have a real size: `side` high, standing on the plane (the plane's 0), side by side along the face from
    /// its start and one above the other, the first and the last of each row and column cut where the face ends.
    /// - Returns: `false` when that would be more pieces than a face is cut into, and nothing is added.
    private mutating func addSizedFace(
        from start: SIMD2<Float>, to end: SIMD2<Float>, base: Float, height: Float, normal: SIMD3<Float>,
        aspect: Float, topV: Float, side: Float
    ) -> Bool {
        let length = simd_distance(start, end)
        let tileLength = side * aspect
        let columns = Int((length / tileLength).rounded(.up))
        let firstRow = Int((base / side).rounded(.down))
        let lastRow = Int((height / side).rounded(.up))
        let rows = lastRow - firstRow
        guard columns > 0, columns <= TableStructureMesh.maximumTilesPerFace, rows > 0, rows <= Self.maximumRowsPerFace else { return false }
        let pictureBottomV = 1 - topV
        for row in firstRow..<lastRow {
            let rowBottom = Float(row) * side
            let bottom = max(base, rowBottom)
            let top = min(height, rowBottom + side)
            guard top > bottom else { continue }
            let bottomV = pictureBottomV + (topV - pictureBottomV) * (bottom - rowBottom) / side
            let upperV = pictureBottomV + (topV - pictureBottomV) * (top - rowBottom) / side
            for column in 0..<columns {
                let from = Float(column) * tileLength
                let to = min(from + tileLength, length)
                let a = start + (end - start) * (from / length)
                let b = start + (end - start) * (to / length)
                let u1 = (to - from) / tileLength
                appendQuad(
                    [SIMD3<Float>(a.x, bottom, a.y), SIMD3<Float>(b.x, bottom, b.y), SIMD3<Float>(b.x, top, b.y), SIMD3<Float>(a.x, top, a.y)],
                    coordinates: [SIMD2<Float>(0, bottomV), SIMD2<Float>(u1, bottomV), SIMD2<Float>(u1, upperV), SIMD2<Float>(0, upperV)],
                    normal: normal
                )
            }
        }
        return true
    }

    /// A face with the picked texture: pictures as high as the face, keeping their proportions, side by side along it. The
    /// last one is cut where the face ends.
    mutating func addFace(
        from start: SIMD2<Float>,
        to end: SIMD2<Float>,
        base: Float,
        height: Float,
        normal: SIMD3<Float>,
        aspect: Float,
        topV: Float,
        pictureHeight: Float? = nil,
        pictureSide: Float? = nil
    ) {
        let length = simd_distance(start, end)
        if let side = pictureSide, side.isFinite, side > 0,
           addSizedFace(from: start, to: end, base: base, height: height, normal: normal, aspect: aspect, topV: topV, side: side) {
            return
        }
        // A picture covers the face from base to top, unless the face is a piece of a bigger one, such as the wall around a
        // window: then a picture is as high as that wall, standing on the plane, and the piece shows its part of it.
        let coveredHeight = pictureHeight.map { max($0, height) } ?? (height - base)
        let origin = pictureHeight == nil ? base : 0
        let tileLength = coveredHeight * aspect
        let count = Int((length / tileLength).rounded(.up))
        let isTiled = count > 0 && count <= TableStructureMesh.maximumTilesPerFace
        let tiles = isTiled ? count : 1
        let step = isTiled ? tileLength : length
        // The vertical texture coordinates of the face's lower and upper edge: the picture runs from `bottomV` at its foot to `topV`.
        let pictureBottomV = 1 - topV
        let bottomV = pictureBottomV + (topV - pictureBottomV) * (base - origin) / coveredHeight
        let upperV = pictureBottomV + (topV - pictureBottomV) * (height - origin) / coveredHeight
        for tile in 0..<tiles {
            let from = Float(tile) * step
            let to = min(from + step, length)
            let t0 = from / length
            let t1 = to / length
            let a = start + (end - start) * t0
            let b = start + (end - start) * t1
            // The picture's own width covered by this tile: all of it, except for the last, cut one.
            let u1 = isTiled ? (to - from) / tileLength : 1
            appendQuad(
                [
                    SIMD3<Float>(a.x, base, a.y), SIMD3<Float>(b.x, base, b.y),
                    SIMD3<Float>(b.x, height, b.y), SIMD3<Float>(a.x, height, a.y)
                ],
                coordinates: [
                    SIMD2<Float>(0, bottomV), SIMD2<Float>(u1, bottomV),
                    SIMD2<Float>(u1, upperV), SIMD2<Float>(0, upperV)
                ],
                normal: normal
            )
        }
    }
}
