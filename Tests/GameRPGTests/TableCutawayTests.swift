// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing
import simd

@testable import GameRPG

/// The decision which walls the 3D table lowers so that the camera sees into the building.
@Suite("Table cutaway", .tags(.table3D))
struct TableCutawayTests {
    /// A box of four walls around the origin, 4 wide: north and south walls run along x (their faces look north and south),
    /// west and east walls along z.
    private let north = TableCutaway.Piece(id: UUID(), center: SIMD2(0, -2), normal: SIMD2(0, 1))
    private let south = TableCutaway.Piece(id: UUID(), center: SIMD2(0, 2), normal: SIMD2(0, 1))
    private let west = TableCutaway.Piece(id: UUID(), center: SIMD2(-2, 0), normal: SIMD2(1, 0))
    private let east = TableCutaway.Piece(id: UUID(), center: SIMD2(2, 0), normal: SIMD2(1, 0))

    private var box: [TableCutaway.Piece] { [north, south, west, east] }

    @Test("A camera in the south lowers the south wall only")
    func southCamera() {
        #expect(TableCutaway.lowered(box, camera: SIMD2(0, 10)) == [south.id])
    }

    @Test("A camera in the north lowers the north wall only")
    func northCamera() {
        #expect(TableCutaway.lowered(box, camera: SIMD2(0, -10)) == [north.id])
    }

    @Test("A camera in the east lowers the east wall only")
    func eastCamera() {
        #expect(TableCutaway.lowered(box, camera: SIMD2(10, 0)) == [east.id])
    }

    @Test("A camera at a corner lowers both walls that face it")
    func cornerCamera() {
        #expect(TableCutaway.lowered(box, camera: SIMD2(8, 8)) == [south.id, east.id])
    }

    @Test("A camera right above the middle lowers nothing")
    func topDown() {
        #expect(TableCutaway.lowered(box, camera: .zero).isEmpty)
        #expect(TableCutaway.lowered(box, camera: SIMD2(0.001, 0)).isEmpty)
    }

    @Test("A wall inside the near half that faces the camera is lowered, one in the far half is not")
    func innerWalls() {
        let nearInner = TableCutaway.Piece(id: UUID(), center: SIMD2(0, 1), normal: SIMD2(0, 1))
        let farInner = TableCutaway.Piece(id: UUID(), center: SIMD2(0, -1), normal: SIMD2(0, 1))
        let lowered = TableCutaway.lowered(box + [nearInner, farInner], camera: SIMD2(0, 10))
        #expect(lowered.contains(nearInner.id))
        #expect(!lowered.contains(farInner.id))
    }

    @Test("Nothing is lowered without pieces")
    func noPieces() {
        #expect(TableCutaway.lowered([], camera: SIMD2(3, 3)).isEmpty)
        #expect(TableCutaway.middle(of: []) == nil)
    }

    @Test("The piece of an outline has the normal of its longest side and its center")
    func pieceOfARing() throws {
        let id = UUID()
        let ring: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(4, 0), SIMD2(4, 0.2), SIMD2(0, 0.2)]
        let piece = try #require(TableCutaway.piece(id: id, ring: ring))
        #expect(piece.id == id)
        #expect(abs(piece.center.x - 2) < 0.0001 && abs(piece.center.y - 0.1) < 0.0001)
        #expect(abs(piece.normal.x) < 0.0001 && abs(abs(piece.normal.y) - 1) < 0.0001)
        #expect(TableCutaway.piece(id: id, ring: [SIMD2(0, 0), SIMD2(1, 0)]) == nil)
        #expect(TableCutaway.piece(id: id, ring: Array(repeating: .zero, count: 4)) == nil)
    }

    @Test("A lowered wall keeps a low rim")
    func rim() {
        #expect(TableCutaway.loweredScale > 0 && TableCutaway.loweredScale < 0.5)
    }
}
#endif
