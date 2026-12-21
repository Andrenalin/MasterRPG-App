// @copyright André Trettin

#if (os(iOS) || os(macOS) || os(visionOS)) && canImport(Testing)
import CoreGraphics
import Foundation
import MapRPG
import Testing

@testable import GameRPG

@Suite("Walls in ground the players cannot see", .tags(.table3D))
struct TableHiddenStructuresTests {
    private func square(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat = 100) -> [CGPoint] {
        [CGPoint(x: x, y: y), CGPoint(x: x + side, y: y), CGPoint(x: x + side, y: y + side), CGPoint(x: x, y: y + side)]
    }

    private func room(_ x: CGFloat, isShown: Bool) -> MapEntryModel {
        MapEntryModel(id: UUID(), name: "", content: "", coordinates: square(x, 0), isShown: isShown)
    }

    /// A wall 10 wide and 40 long, with its middle at `(x, 50)`.
    private func wall(middleX x: CGFloat) -> [CGPoint] {
        [CGPoint(x: x - 5, y: 30), CGPoint(x: x + 5, y: 30), CGPoint(x: x + 5, y: 70), CGPoint(x: x - 5, y: 70)]
    }

    @Test("A wall inside a hidden room is in hidden ground")
    func insideAHiddenRoom() {
        let hidden = room(0, isShown: false)
        #expect(TableHiddenStructures.isInHiddenGround(wall(middleX: 50), hidden: [hidden], shown: [], tolerance: 10))
    }

    @Test("A wall on the edge of a hidden room counts as in it, a wall far away does not")
    func onTheEdge() {
        let hidden = room(0, isShown: false)
        #expect(TableHiddenStructures.isInHiddenGround(wall(middleX: 104), hidden: [hidden], shown: [], tolerance: 10))
        #expect(!TableHiddenStructures.isInHiddenGround(wall(middleX: 300), hidden: [hidden], shown: [], tolerance: 10))
    }

    @Test("A wall between a hidden and a shown room belongs to the shown one, which is seen into")
    func betweenHiddenAndShown() {
        let hidden = room(0, isShown: false)
        let shown = room(100, isShown: true)
        #expect(!TableHiddenStructures.isInHiddenGround(wall(middleX: 100), hidden: [hidden], shown: [shown], tolerance: 10))
    }

    @Test("A long wall that touches a shown room is shown, though its middle is far from the room")
    func touchingAShownRoom() {
        let hidden = MapEntryModel(id: UUID(), name: "", content: "", coordinates: square(0, 0, 300), isShown: false)
        let shown = room(300, isShown: true)
        // A wall whose middle is inside the hidden room, far from the shown one, but whose end reaches into the shown room.
        let wall = [CGPoint(x: 100, y: 40), CGPoint(x: 310, y: 40), CGPoint(x: 310, y: 50), CGPoint(x: 100, y: 50)]
        #expect(TableHiddenStructures.isInHiddenGround(wall, hidden: [hidden], shown: [], tolerance: 10))
        #expect(!TableHiddenStructures.isInHiddenGround(wall, hidden: [hidden], shown: [shown], tolerance: 10))
    }

    @Test("A wall in the middle of a shown room is not in hidden ground")
    func insideAShownRoom() {
        let hidden = room(0, isShown: false)
        let shown = room(300, isShown: true)
        #expect(!TableHiddenStructures.isInHiddenGround(wall(middleX: 350), hidden: [hidden], shown: [shown], tolerance: 10))
    }

    @Test("An outline without points is in no ground")
    func noPoints() {
        #expect(!TableHiddenStructures.isInHiddenGround([], hidden: [room(0, isShown: false)], shown: [], tolerance: 10))
    }
}
#endif
