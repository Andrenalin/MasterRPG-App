// @copyright André Trettin

#if os(iOS) && canImport(RoomPlan)

import Foundation
import RoomPlan
import simd

extension RoomScanPlan {
    /// The plan of a merged scan. RoomPlan scans in meters with y up, so a point on the floor is (x, z).
    init(structure: CapturedStructure) {
        var rooms: [Room] = []
        for (index, room) in structure.rooms.enumerated() {
            rooms.append(Room(
                id: room.identifier,
                name: "",
                story: room.story,
                outline: Self.outline(of: room, fallbackIndex: index)
            ))
        }
        var surfaces: [Surface] = []
        surfaces += structure.walls.map { Self.surface($0, kind: .wall) }
        surfaces += structure.doors.map { Self.surface($0, kind: .door) }
        surfaces += structure.windows.map { Self.surface($0, kind: .window) }
        surfaces += structure.openings.map { Self.surface($0, kind: .opening) }
        self.init(rooms: rooms, surfaces: surfaces)
    }

    private static func ground(_ point: SIMD3<Float>) -> SIMD2<Float> {
        SIMD2(point.x, point.z)
    }

    private static func worldPoint(_ local: SIMD3<Float>, _ transform: simd_float4x4) -> SIMD3<Float> {
        let world = transform * SIMD4(local, 1)
        return SIMD3(world.x, world.y, world.z)
    }

    /// The line a wall, door, window or opening takes on the floor: its width along its own x axis, around its middle.
    private static func surface(_ surface: CapturedRoom.Surface, kind: SurfaceKind) -> Surface {
        let transform = surface.transform
        let center = SIMD3(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        let axis = SIMD3(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z)
        let half = axis * (surface.dimensions.x / 2)
        return Surface(
            id: surface.identifier,
            kind: kind,
            parentId: surface.parentIdentifier,
            start: ground(center - half),
            end: ground(center + half),
            bottom: center.y - surface.dimensions.y / 2,
            top: center.y + surface.dimensions.y / 2,
            // Without the floor, an upper wall was found in the ground-floor room below it and drawn there.
            story: surface.story
        )
    }

    /// The outline of the floor of a room: its floor polygon, else the box of its floor, else the hull of its walls.
    private static func outline(of room: CapturedRoom, fallbackIndex: Int) -> [SIMD2<Float>] {
        for floor in room.floors {
            let corners = floor.polygonCorners.map { ground(worldPoint($0, floor.transform)) }
            if corners.count >= 3 { return corners }
        }
        if let floor = room.floors.first {
            let width = floor.dimensions.x / 2
            let depth = floor.dimensions.y / 2
            let box: [SIMD3<Float>] = [SIMD3(-width, -depth, 0), SIMD3(width, -depth, 0), SIMD3(width, depth, 0), SIMD3(-width, depth, 0)]
            return box.map { ground(worldPoint($0, floor.transform)) }
        }
        let wallPoints = room.walls.flatMap { wall -> [SIMD2<Float>] in
            let line = surface(wall, kind: .wall)
            return [line.start, line.end]
        }
        return RoomScanGeometry.convexHull(wallPoints)
    }
}

#endif
