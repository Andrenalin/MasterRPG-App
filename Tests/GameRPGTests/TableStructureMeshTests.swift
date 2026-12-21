// @copyright André Trettin

#if (os(iOS) || os(macOS) || os(visionOS)) && canImport(Testing)
import CoreGraphics
import Foundation
import RealityKit
import Testing
import simd

@testable import GameRPG

@Suite("Walls, doors and windows on the table", .tags(.table3D))
struct TableStructureMeshTests {
    private let board = TableStructureMesh.BoardCoordinates(width: 4, depth: 2, topV: 0)
    /// A 1 m x 0.2 m wall in the middle of the plane, drawn counter-clockwise in x, z.
    private let wall: [SIMD2<Float>] = [[-0.5, -0.1], [0.5, -0.1], [0.5, 0.1], [-0.5, 0.1]]

    private func normal(of part: TableStructureMesh.Part, triangle: Int) -> SIMD3<Float> {
        let a = part.positions[Int(part.indices[triangle * 3])]
        let b = part.positions[Int(part.indices[triangle * 3 + 1])]
        let c = part.positions[Int(part.indices[triangle * 3 + 2])]
        return simd_normalize(simd_cross(b - a, c - a))
    }

    @Test("A board with a fixed point reads one spot of the picture for the whole piece: the wall around a window is one colour")
    func fixedPointReadsOneSpot() throws {
        var fixed = board
        fixed.fixedPoint = SIMD2<Float>(1, 0.5)
        let plain = try #require(TableStructureMesh.make(ring: wall, height: 0.3, board: board, faceTextureAspect: nil))
        let one = try #require(TableStructureMesh.make(ring: wall, height: 0.3, board: fixed, faceTextureAspect: nil))

        #expect(plain.board.positions == one.board.positions, "the shape stays where it is")
        #expect(Set(plain.board.coordinates).count > 1)
        // 1 m of the 4 m plane's width and 0.5 m of its 2 m depth from the middle: a quarter of each past the half.
        #expect(Set(one.board.coordinates) == [SIMD2<Float>(0.75, 0.75)])
    }

    @Test("A texture with a real size repeats along and up the face from the plane, instead of one picture as high as the wall")
    func sizedPicturesRepeat() throws {
        // The wall is 1 m long and 2 m high; a picture is half a meter: two columns and four rows on each long face.
        let sized = try #require(TableStructureMesh.make(ring: wall, height: 2, board: board, faceTextureAspect: 1, faceTextureSide: 0.5))
        let one = try #require(TableStructureMesh.make(ring: wall, height: 2, board: board, faceTextureAspect: 1))
        #expect(sized.faces.positions.count > one.faces.positions.count * 4)
        // With topV 0 the picture's foot is at v = 1 and its top at 0: every piece shows a whole picture here.
        #expect(Set(sized.faces.coordinates.map(\.y)) == [1, 0])
        #expect(sized.faces.coordinates.map(\.x).contains(1), "the long faces show whole pictures along")
        #expect((sized.faces.coordinates.map(\.x).max() ?? 0) <= 1)
        #expect(sized.faces.positions.map(\.y).max() == 2)
        #expect(sized.faces.positions.map(\.y).min() == 0)
    }

    @Test("A piece that does not start on the plane takes its part of the row's picture, the same as the wall beside it")
    func sizedPicturesContinueAbove() throws {
        // A piece from 0.9 m to 1.2 m: the row from 1 m to 1.5 m is cut at the bottom of the piece's first piece.
        let above = try #require(TableStructureMesh.make(ring: wall, height: 1.2, base: 0.9, board: board, faceTextureAspect: 1, faceTextureSide: 0.5))
        let ys = Set(above.faces.positions.map(\.y))
        #expect(ys == [0.9, 1.0, 1.2], "cut where the pictures are cut")
        // The piece from 0.9 to 1 is the top fifth of the picture from 0.5 to 1.
        #expect(above.faces.coordinates.map(\.y).contains { abs($0 - 0.2) < 0.0001 })
    }

    @Test("A face that would need too many pieces keeps one stretched picture")
    func sizedPicturesAreLimited() throws {
        let tiny = try #require(TableStructureMesh.make(ring: wall, height: 2, board: board, faceTextureAspect: 1, faceTextureSide: 0.0005))
        let one = try #require(TableStructureMesh.make(ring: wall, height: 2, board: board, faceTextureAspect: 1))
        #expect(tiny.faces.positions.count == one.faces.positions.count)
    }

    @Test("A piece of a higher wall shows its part of the wall's picture: the wall above a window continues the picture of the wall beside it")
    func pieceOfAHigherWall() throws {
        let whole = try #require(TableStructureMesh.make(ring: wall, height: 0.5, board: board, faceTextureAspect: 1))
        let above = try #require(TableStructureMesh.make(ring: wall, height: 0.5, base: 0.4, board: board, faceTextureAspect: 1, faceTextureHeight: 0.5))
        let alone = try #require(TableStructureMesh.make(ring: wall, height: 0.5, base: 0.4, board: board, faceTextureAspect: 1))

        // With topV 0 the picture's foot is at v = 1 and its top at 0.
        #expect(Set(whole.faces.coordinates.map(\.y)) == [1, 0])
        #expect(abs((above.faces.coordinates.map(\.y).max() ?? 0) - 0.2) < 0.0001, "the piece starts four fifths up the picture")
        #expect(above.faces.coordinates.map(\.y).min() == 0, "and ends at its top")
        #expect(Set(alone.faces.coordinates.map(\.y)) == [1, 0], "a piece with no wall to belong to shows a whole picture")
    }

    @Test("A wall has a top at its height and a face on each side, all on the board's texture without a picked one")
    func plainWall() throws {
        let mesh = try #require(TableStructureMesh.make(ring: wall, height: 0.3, board: board, faceTextureAspect: nil))

        #expect(mesh.faces.isEmpty)
        // 4 top corners + 4 faces of 4 corners; 2 triangles each.
        #expect(mesh.board.positions.count == 20)
        #expect(mesh.board.indices.count == 30)
        #expect(mesh.board.positions.map(\.y).max() == 0.3)
        #expect(mesh.board.positions.map(\.y).min() == 0)
    }

    @Test("A shape that starts above the plane, like the wall over a door, has an underside and faces between its base and top")
    func raisedShape() throws {
        let mesh = try #require(TableStructureMesh.make(ring: wall, height: 0.5, base: 0.3, board: board, faceTextureAspect: nil))

        #expect(mesh.board.positions.map(\.y).max() == 0.5)
        #expect(mesh.board.positions.map(\.y).min() == 0.3)
        // The top, the underside and four faces.
        #expect(mesh.board.positions.count == 24)
        let downward = mesh.board.normals.filter { $0 == SIMD3<Float>(0, -1, 0) }
        #expect(downward.count == 4)
        #expect(TableStructureMesh.make(ring: wall, height: 0.3, base: 0.3, board: board, faceTextureAspect: nil) == nil)
    }

    @Test("The triangles face out: the top up, every face away from the shape, whichever way the outline is drawn")
    func windingFacesOut() throws {
        for ring in [wall, Array(wall.reversed())] {
            let mesh = try #require(TableStructureMesh.make(ring: ring, height: 0.3, board: board, faceTextureAspect: nil))
            for triangle in 0..<(mesh.board.indices.count / 3) {
                let facing = normal(of: mesh.board, triangle: triangle)
                let stored = mesh.board.normals[Int(mesh.board.indices[triangle * 3])]
                #expect(simd_dot(facing, stored) > 0.99, "triangle \(triangle) winds the way its normal points")
                if stored.y == 0 {
                    // A face's normal points away from the centre of the shape.
                    let centre = mesh.board.positions[Int(mesh.board.indices[triangle * 3])]
                    #expect(simd_dot(SIMD3<Float>(centre.x, 0, centre.z), stored) > 0)
                }
            }
        }
    }

    @Test("The top and the faces cover the board's texture at their own spot seen from above")
    func boardCoordinates() throws {
        let mesh = try #require(TableStructureMesh.make(ring: wall, height: 0.3, board: board, faceTextureAspect: nil))

        for (position, coordinate) in zip(mesh.board.positions, mesh.board.coordinates) {
            #expect(abs(coordinate.x - (position.x / 4 + 0.5)) < 0.0001)
            #expect(abs(coordinate.y - (position.z / 2 + 0.5)) < 0.0001)
        }
        let flipped = try #require(TableStructureMesh.make(
            ring: wall, height: 0.3, board: .init(width: 4, depth: 2, topV: 1), faceTextureAspect: nil
        ))
        #expect(abs(flipped.board.coordinates[0].y - (1 - (flipped.board.positions[0].z / 2 + 0.5))) < 0.0001)
    }

    @Test("A picked texture covers the faces only, in pictures as high as the wall keeping their proportions")
    func texturedFaces() throws {
        // 0.3 m high, a square picture: a 1 m side takes 4 pictures (the last cut), a 0.2 m side one (cut).
        let mesh = try #require(TableStructureMesh.make(ring: wall, height: 0.3, board: board, faceTextureAspect: 1))

        #expect(mesh.board.positions.count == 4, "only the top stays on the board's texture")
        #expect(mesh.faces.positions.count == (4 + 1 + 4 + 1) * 4)
        let widest = mesh.faces.coordinates.map(\.x).max() ?? 0
        #expect(widest == 1)
        // The first picture of a face is whole, and its top row lies on the top of the face.
        #expect(mesh.faces.coordinates[0] == SIMD2<Float>(0, 1))
        #expect(mesh.faces.coordinates[3] == SIMD2<Float>(0, 0))
        // The last picture of the 1 m face is cut after 0.1 m of 0.3 m.
        let cut = mesh.faces.coordinates.filter { $0.x > 0 && $0.x < 1 }.map(\.x)
        #expect(cut.contains { abs($0 - 0.1 / 0.3) < 0.0001 })
    }

    @Test("A very long face takes one stretched picture")
    func longFaceIsStretched() throws {
        let long: [SIMD2<Float>] = [[0, 0], [1000, 0], [1000, 0.1], [0, 0.1]]
        let mesh = try #require(TableStructureMesh.make(ring: long, height: 0.01, board: board, faceTextureAspect: 1))

        // Two long faces and two short ones of one picture each, none cut into hundreds.
        #expect(mesh.faces.positions.count < 100)
    }

    @Test("No area or no height is no shape")
    func degenerate() {
        #expect(TableStructureMesh.make(ring: [[0, 0], [1, 0]], height: 0.3, board: board, faceTextureAspect: nil) == nil)
        #expect(TableStructureMesh.make(ring: wall, height: 0, board: board, faceTextureAspect: nil) == nil)
        #expect(TableStructureMesh.make(ring: [[0, 0], [1, 0], [2, 0]], height: 0.3, board: board, faceTextureAspect: nil) == nil)
    }

    @Test("The board's own plane puts the picture's top row at the vertical coordinate the table assumes")
    @MainActor
    func planeConvention() throws {
        let plane = MeshResource.generatePlane(width: 4, depth: 2)
        let part = try #require(plane.contents.models.first?.parts.first)
        let positions = Array(part.positions.elements)
        let coordinates = Array(try #require(part.textureCoordinates).elements)
        let far = try #require(zip(positions, coordinates).first { $0.0.z < -0.9 && $0.0.x < -1.9 })
        let near = try #require(zip(positions, coordinates).first { $0.0.z > 0.9 && $0.0.x > 1.9 })

        #expect(far.1.x == 0, "the left edge of the plane is the left edge of the picture")
        #expect(near.1.x == 1)
        #expect(far.1.y == Board.planeTopV, "the far edge (z = -depth/2) carries the picture's top row")
        #expect(near.1.y == 1 - Board.planeTopV)
        // The picture's top row is where the board's coordinates put the far edge.
        let board = TableStructureMesh.BoardCoordinates(width: 4, depth: 2, topV: Board.planeTopV)
        #expect(board.coordinates(x: -2, z: -1) == far.1)
        #expect(board.coordinates(x: 2, z: 1) == near.1)
    }
}
#endif
