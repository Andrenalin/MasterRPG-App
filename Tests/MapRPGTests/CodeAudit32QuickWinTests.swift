// @copyright André Trettin

import Foundation
import Testing
import simd

@testable import MapRPG

@MainActor
@Suite("Code audit 32, quick wins")
struct CodeAudit32QuickWinTests {
    @Test("A map without a photo opens no editor cover on iOS, where it could not be closed")
    func editorNeedsPhotoOnIOS() {
        let model = MapModel.empty(UUID())
        model.photoId = nil

#if os(iOS)
        #expect(!MapEditorKind.map.isAvailable(for: model))
        #expect(!MapEditorKind.tile.isAvailable(for: model))
#else
        #expect(MapEditorKind.map.isAvailable(for: model))
#endif

        model.photoId = UUID()
        #expect(MapEditorKind.map.isAvailable(for: model))
        #expect(MapEditorKind.tile.isAvailable(for: model))
    }

    @Test("Walls that know their floor are laid out with that floor, although the floors lie on top of each other")
    func wallsFollowTheirFloor() throws {
        // Given the same room on two floors, scanned above each other.
        func floor(_ story: Int) -> (room: RoomScanPlan.Room, wall: RoomScanPlan.Surface) {
            (
                .init(id: UUID(), name: "Hall", story: story, outline: [SIMD2(0, 0), SIMD2(4, 0), SIMD2(4, 3), SIMD2(0, 3)]),
                .init(id: UUID(), kind: .wall, parentId: nil, start: SIMD2(0, 0), end: SIMD2(4, 0), bottom: 0, top: 2.5, story: story)
            )
        }
        let ground = floor(0)
        let upper = floor(1)

        // When they are laid out.
        let layout = RoomScanLayout(plan: RoomScanPlan(rooms: [ground.room, upper.room], surfaces: [ground.wall, upper.wall]))

        // Then the upper wall stands beside the ground floor, with the upper room.
        let groundRight = try #require(layout.rooms.first { $0.story == 0 }?.outline.map(\.x).max())
        let upperWall = try #require(layout.pieces.first { $0.id == upper.wall.id })
        #expect(min(upperWall.start.x, upperWall.end.x) > groundRight)
    }
}
