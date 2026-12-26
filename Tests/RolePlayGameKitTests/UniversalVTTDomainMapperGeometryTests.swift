// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import MapRPG
import Testing

@testable import RolePlayGameKit

/// Every coordinate of a Universal VTT file is given in grid squares from the map's origin; the Map wants pixels from its corner.
@MainActor
@Suite("Universal VTT geometry")
struct UniversalVTTDomainMapperGeometryTests {
    private func point(_ x: Double, _ y: Double) -> UniversalVTTPoint { UniversalVTTPoint(x: x, y: y) }

    private func portal(position: UniversalVTTPoint? = nil, bounds: [UniversalVTTPoint] = [], rotation: Double? = nil, isClosed: Bool) -> UniversalVTTPortal {
        UniversalVTTPortal(position: position, bounds: bounds, rotation: rotation, isClosed: isClosed, isFreestanding: false, rawData: .object([:]))
    }

    private func mapped(portals: [UniversalVTTPortal] = [], lights: [UniversalVTTLight] = []) async throws -> (FoundryMappedImport, MapModel) {
        let document = UniversalVTTDocument(
            formatVersion: 0.3,
            resolution: UniversalVTTResolution(mapOrigin: point(2, 3), mapSize: point(10, 8), pixelsPerGrid: 50),
            lineOfSight: [[point(2, 3), point(4, 3), point(4, 5)], [point(9, 9)]],
            objectsLineOfSight: [[point(5, 5), point(6, 6)]],
            portals: portals,
            lights: lights,
            imageResource: FoundryPackageResource(logicalPath: "map.png", packagePath: nil, location: .packaged, byteCount: nil, sha256: nil),
            rawData: .object([:])
        )
        let result = try await UniversalVTTDomainMapper().map(
            document: document, sourceUrl: URL(filePath: "/tmp/Keep.dd2vtt"),
            sourceScopeId: try #require(UUID(uuidString: "5C0B1A57-3F3E-4D0B-9B52-0E3B8F6F2A14")),
            resourceLoader: { _ in Data() }
        )
        let map = try #require(result.batch.items.first { $0.module == .map }?.model as? MapModel)
        return (result, map)
    }

    @Test("Size, scale and line of sight are turned from grid squares into pixels from the origin")
    func originAndScale() async throws {
        let (result, map) = try await mapped()

        #expect(map.width == 500)
        #expect(map.height == 400)
        #expect(map.hexMapScale == 50)
        // Two segments of the wall path and one of the object; a path of one point is no wall.
        #expect(map.walls.map(\.start) == [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 150, y: 100)])
        #expect(map.walls.map(\.end) == [CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 150)])
        #expect(map.walls.allSatisfy { $0.doorType != .door })
        #expect(map.photoId == result.batch.items.first { $0.module == .photo }?.id)
        #expect(result.batch.warnings.isEmpty)
    }

    @Test("A portal is a door, open or closed, from its bounds or from its position and rotation")
    func portals() async throws {
        let (_, map) = try await mapped(portals: [
            portal(bounds: [point(3, 4), point(3, 5)], isClosed: true),
            portal(position: point(5, 6), rotation: .pi / 2, isClosed: false),
            portal(position: point(5, 6), isClosed: true),
            portal(isClosed: true)
        ])

        let doors = map.walls.filter { $0.doorType == .door }
        try #require(doors.count == 3, "a portal without a place is left out")
        #expect(doors.map(\.doorState) == [.closed, .open, .closed])
        #expect(doors[0].start == CGPoint(x: 50, y: 50))
        #expect(doors[0].end == CGPoint(x: 50, y: 100))
        // Turned by 90 degrees, one square long, around (5, 6).
        #expect(abs(doors[1].start.x - 150) < 0.001)
        #expect(abs(doors[1].start.y - 125) < 0.001)
        #expect(abs(doors[1].end.x - 150) < 0.001)
        #expect(abs(doors[1].end.y - 175) < 0.001)
        // Without a rotation it lies flat.
        #expect(doors[2].start == CGPoint(x: 125, y: 150))
        #expect(doors[2].end == CGPoint(x: 175, y: 150))
    }

    @Test("Lights are not placed, and the import says so")
    func lights() async throws {
        let light = UniversalVTTLight(position: point(3, 4), range: 4, intensity: 1, color: nil, castsShadows: nil, rawData: .object([:]))

        let (result, map) = try await mapped(lights: [light])

        #expect(map.description.contains("1 light definitions"))
        #expect(result.rawOnlyDocumentCount == 1)
        #expect(!result.batch.warnings.isEmpty)
        #expect(result.batch.items.first { $0.module == .map }?.warnings.isEmpty == false)
    }
}
