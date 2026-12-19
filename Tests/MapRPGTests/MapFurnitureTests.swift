// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing
import simd

@testable import MapRPG

@Suite("Map furniture")
struct MapFurnitureTests {
    private static func settings(_ structure: MapGeneratorStructure, _ purpose: MapGeneratorPurpose, rooms: Int, seed: UInt64) -> MapGeneratorSettings {
        var settings = MapGeneratorSettings()
        settings.structure = structure
        settings.purpose = purpose
        settings.roomCount = rooms
        settings.floors = rooms >= 12 ? 2 : 1
        settings.seed = seed
        return settings
    }

    private static var samples: [MapGeneratorSettings] {
        var result: [MapGeneratorSettings] = []
        var seed: UInt64 = 500
        for structure in MapGeneratorStructure.allCases where structure != .cave {
            for purpose in MapGeneratorPurpose.purposes(for: structure) {
                for rooms in [4, 9, 20] {
                    seed += 1
                    result.append(settings(structure, purpose, rooms: rooms, seed: seed))
                }
            }
        }
        return result
    }

    // MARK: - Generator

    @Test("Furniture stands inside its room, and no two pieces overlap", arguments: samples)
    func standsInsideRooms(_ settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        for item in result.plan.furniture {
            let corners = MapFurnitureShape.footprint(
                center: CGPoint(x: Double(item.center.x), y: Double(item.center.y)),
                width: CGFloat(item.width), depth: CGFloat(item.depth), angle: CGFloat(item.angle)
            )
            let room = result.plan.rooms.first { $0.story == item.story && RoomScanGeometry.contains($0.outline, point: item.center) }
            #expect(room != nil, "\(item.kind) is in no room")
            guard let room else { continue }
            for corner in corners {
                let point = SIMD2<Float>(Float(corner.x), Float(corner.y))
                #expect(RoomScanGeometry.contains(room.outline, point: point, tolerance: 0.01), "\(item.kind) pokes out of its room")
            }
        }
        // A carpet lies under what stands on it, and the treads of a staircase are no furniture of a room.
        let rectangles = result.plan.furniture.filter { !$0.kind.isFlat && $0.kind != .step }.map { item -> (story: Int, box: CGRect) in
            let turned = item.angle.truncatingRemainder(dividingBy: .pi) != 0
            let width = CGFloat(turned ? item.depth : item.width)
            let depth = CGFloat(turned ? item.width : item.depth)
            return (item.story, CGRect(x: CGFloat(item.center.x) - width / 2, y: CGFloat(item.center.y) - depth / 2, width: width, height: depth))
        }
        for first in rectangles.indices {
            for second in rectangles.indices where second > first && rectangles[first].story == rectangles[second].story {
                #expect(!rectangles[first].box.intersects(rectangles[second].box), "two pieces overlap")
            }
        }
    }

    @Test("Furniture leaves the squares in front of every door free", arguments: samples)
    func keepsDoorsFree(_ settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        let doors = result.plan.surfaces.filter { $0.kind == .door }
        for item in result.plan.furniture where item.kind != .step {
            for door in doors {
                let middle = (door.start + door.end) / 2
                #expect(simd_distance(middle, item.center) > 0.45, "\(item.kind) stands in a door")
            }
        }
    }

    @Test("The same answers and seed give the same furniture")
    func isDeterministic() {
        let settings = Self.settings(.building, .tavern, rooms: 12, seed: 7)
        #expect(MapGeneratorBuilder.generate(settings).plan.furniture == MapGeneratorBuilder.generate(settings).plan.furniture)
    }

    @Test("Furniture does not change the layout")
    func leavesTheLayoutAlone() {
        var settings = Self.settings(.building, .manor, rooms: 14, seed: 99)
        let furnished = MapGeneratorBuilder.generate(settings)
        settings.furnishes = false
        let bare = MapGeneratorBuilder.generate(settings)
        #expect(furnished.plan.rooms == bare.plan.rooms)
        #expect(furnished.plan.surfaces == bare.plan.surfaces)
        // Only the treads of the staircases stay: they are no furniture of a room.
        #expect(bare.plan.furniture.allSatisfy { $0.kind == .step })
        #expect(!furnished.plan.furniture.isEmpty)
    }

    @Test("A bedroom has a bed and a dining room a table with chairs")
    func roomsGetWhatTheyAreFor() {
        var beds = 0
        var diningTables = 0
        var chairs = 0
        for seed in UInt64(1)...12 {
            let result = MapGeneratorBuilder.generate(Self.settings(.building, .manor, rooms: 20, seed: seed))
            for room in result.rooms {
                guard let planRoom = result.plan.rooms.first(where: { $0.id == room.id }) else { continue }
                let inside = result.plan.furniture.filter { $0.story == planRoom.story && RoomScanGeometry.contains(planRoom.outline, point: $0.center) }
                if room.kind == .bedroom || room.kind == .masterBedroom { beds += inside.count { $0.kind == .bed } }
                if room.kind == .diningRoom {
                    diningTables += inside.count { $0.kind == .table }
                    chairs += inside.count { $0.kind == .chair }
                }
            }
        }
        #expect(beds > 0)
        #expect(diningTables > 0)
        #expect(chairs > 0)
    }

    @Test("Caves are not furnished")
    func cavesStayBare() {
        #expect(MapGeneratorBuilder.generate(Self.settings(.cave, .lair, rooms: 10, seed: 3)).plan.furniture.isEmpty)
    }

    // MARK: - Entries

    @Test("The layout turns every piece into a furniture entry with the texture of the app")
    func makesEntries() throws {
        let result = MapGeneratorBuilder.generate(Self.settings(.building, .tavern, rooms: 8, seed: 5))
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        let entries = layout.mapEntries().filter(\.isFurniture)
        #expect(entries.count == result.plan.furniture.count)
        for entry in entries {
            #expect(entry.isStructure)
            #expect(!entry.isRoom)
            #expect(entry.coordinates.count == 4)
            #expect(entry.furnitureKind != nil)
            let textureId = try #require(entry.textureId)
            #expect(MapSystemTexture.isSystem(textureId))
            #expect((entry.standingHeight ?? 0) > 0)
        }
    }

    // MARK: - Shape

    @Test("A table is a top on two trestles, standing as high as its entry")
    func tableParts() {
        let footprint = MapFurnitureShape.footprint(center: CGPoint(x: 100, y: 100), width: 80, depth: 45, angle: 0)
        let entry = MapEntryModel(id: UUID(), name: "", content: "", coordinates: footprint, roomType: .furniture, standingHeight: 37.5, furnitureKind: .table)
        let parts = MapFurnitureShape.parts(of: entry, forCanvas: CGSize(width: 1000, height: 1000))
        #expect(parts.count == MapFurnitureKind.table.parts.count)
        #expect(parts.map(\.top).max() == 37.5)
        #expect(parts.map(\.base).min() == 0)
        // The top covers the whole footprint.
        let top = parts[0].coordinates
        #expect(top.map(\.x).min() == 60)
        #expect(top.map(\.x).max() == 140)
    }

    @Test("Turning the piece turns its parts")
    func partsFollowTheTurn() {
        let straight = MapFurnitureShape.footprint(center: .zero, width: 20, depth: 10, angle: 0)
        let turned = MapFurnitureShape.footprint(center: .zero, width: 20, depth: 10, angle: .pi / 2)
        let canvas = CGSize(width: 1000, height: 1000)
        let first = MapFurnitureShape.parts(of: MapEntryModel(id: UUID(), name: "", content: "", coordinates: straight, roomType: .furniture, furnitureKind: .chest), forCanvas: canvas)
        let second = MapFurnitureShape.parts(of: MapEntryModel(id: UUID(), name: "", content: "", coordinates: turned, roomType: .furniture, furnitureKind: .chest), forCanvas: canvas)
        let wide = first[0].coordinates
        let tall = second[0].coordinates
        #expect(abs((wide.map(\.x).max() ?? 0) - (wide.map(\.x).min() ?? 0) - 20) < 0.001)
        #expect(abs((tall.map(\.y).max() ?? 0) - (tall.map(\.y).min() ?? 0) - 20) < 0.001)
    }

    @Test("A round piece has a round outline")
    func roundParts() {
        let footprint = MapFurnitureShape.footprint(center: .zero, width: 12, depth: 12, angle: 0)
        let entry = MapEntryModel(id: UUID(), name: "", content: "", coordinates: footprint, roomType: .furniture, furnitureKind: .barrel)
        let parts = MapFurnitureShape.parts(of: entry, forCanvas: CGSize(width: 100, height: 100))
        #expect(parts.count == 1)
        #expect(parts[0].coordinates.count == MapFurnitureShape.roundCornerCount)
    }

    @Test("Without a height of its own a piece stands as high as its kind is for its width")
    func defaultHeight() {
        let footprint = MapFurnitureShape.footprint(center: .zero, width: 160, depth: 90, angle: 0)
        let entry = MapEntryModel(id: UUID(), name: "", content: "", coordinates: footprint, roomType: .furniture, furnitureKind: .table)
        #expect(abs(MapStructureShape.height(of: entry, forCanvas: CGSize(width: 1000, height: 1000)) - 75) < 0.001)
    }

    @Test("An entry without a kind is one box over its outline")
    func fallsBackToABox() {
        let entry = MapEntryModel(id: UUID(), name: "", content: "", coordinates: [.zero, CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)], roomType: .furniture, standingHeight: 5)
        let parts = MapFurnitureShape.parts(of: entry, forCanvas: CGSize(width: 100, height: 100))
        #expect(parts == [MapFurniturePlacedPart(coordinates: entry.coordinates, base: 0, top: 5)])
    }

    @Test("The kind survives encoding")
    func kindIsCoded() throws {
        let entry = MapEntryModel(id: UUID(), name: "Bed", content: "", coordinates: [], roomType: .furniture, standingBase: 2, furnitureKind: .bed)
        let decoded = try JSONDecoder().decode(MapEntryModel.self, from: JSONEncoder().encode(entry))
        #expect(decoded.furnitureKind == .bed)
        #expect(decoded.roomType == .furniture)
        #expect(decoded.standingBase == 2)
    }

    // MARK: - System textures

    @Test("Every texture of the app has its own id, which no Photo has")
    func textureIds() {
        let ids = MapGeneratorFloorTexture.allCases.map(MapSystemTexture.id(of:))
        #expect(Set(ids).count == MapGeneratorFloorTexture.allCases.count)
        for texture in MapGeneratorFloorTexture.allCases {
            #expect(MapSystemTexture.texture(for: MapSystemTexture.id(of: texture)) == texture)
        }
        #expect(!MapSystemTexture.isSystem(UUID()))
    }

    @Test("A texture of the app is drawn as a picture")
    @MainActor
    func texturePictures() throws {
        for texture in MapGeneratorFloorTexture.allCases {
            let image = try #require(MapSystemTexture.image(of: texture))
            #expect(image.width == MapSystemTexture.tilePixels)
            #expect(image.height == MapSystemTexture.tilePixels)
        }
    }

    @Test("The texture store lists the textures of the app like those of Photos")
    @MainActor
    func storeListsSystemTextures() {
        let ids = Set(MapGeneratorFloorTexture.allCases.map(MapSystemTexture.id(of:)))
        let entries = ids.map { MapEntryModel(id: UUID(), name: "", content: "", coordinates: [], roomType: .wall, textureId: $0) }
        #expect(MapStructureTextureStore.textureIds(of: entries) == ids)
    }
}
