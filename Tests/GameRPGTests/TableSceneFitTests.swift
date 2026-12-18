// @copyright André Trettin

#if (os(iOS) || os(macOS) || os(visionOS)) && canImport(Testing)
import CoreGraphics
import Foundation
import Testing
import simd

@testable import GameRPG

@Suite("Scanned building on the table", .tags(.table3D))
struct TableSceneFitTests {
    /// Where a point of the model ends up on the table.
    private func tablePoint(_ point: SIMD3<Float>, _ fit: TableSceneFit) -> SIMD3<Float> {
        let scaled = point * fit.scale
        let cosine = cos(fit.yaw)
        let sine = sin(fit.yaw)
        return fit.position + SIMD3<Float>(
            scaled.x * cosine + scaled.z * sine,
            scaled.y,
            -scaled.x * sine + scaled.z * cosine
        )
    }

    private let floorY = MapTableProjection.pinHeight
    private let sceneMin = SIMD3<Float>(-3, -0.1, 2)
    private let sceneMax = SIMD3<Float>(7, 2.4, 7)
    private let footprint = CGRect(x: 100, y: 100, width: 1000, height: 500)

    @Test("The footprint corners of the model land on the footprint's corners of the map", arguments: [false, true])
    func cornersLandOnTheFootprint(quarterTurned: Bool) throws {
        // 1200 x 800 is landscape: with the quarter turn it lies turned on the table, without it it does not.
        let projection = MapTableProjection(imageSize: CGSize(width: 1200, height: 800), rotatesLandscapeMap: quarterTurned)
        let fit = try #require(TableSceneFit.make(
            sceneMin: sceneMin, sceneMax: sceneMax, footprint: footprint, projection: projection, floorY: floorY
        ))

        let first = projection.mapLocation(for: tablePoint(SIMD3(sceneMin.x, 0, sceneMin.z), fit))
        let second = projection.mapLocation(for: tablePoint(SIMD3(sceneMax.x, 0, sceneMax.z), fit))
        #expect(abs(first.x - footprint.minX) < 0.5)
        #expect(abs(first.y - footprint.minY) < 0.5)
        #expect(abs(second.x - footprint.maxX) < 0.5)
        #expect(abs(second.y - footprint.maxY) < 0.5)
        #expect(fit.yaw == (quarterTurned ? -.pi / 2 : 0))
    }

    @Test("The model's lowest point rests on the board")
    func floorRestsOnTheBoard() throws {
        let projection = MapTableProjection(imageSize: CGSize(width: 1200, height: 800), rotatesLandscapeMap: false)
        let fit = try #require(TableSceneFit.make(
            sceneMin: sceneMin, sceneMax: sceneMax, footprint: footprint, projection: projection, floorY: floorY
        ))

        #expect(abs(tablePoint(sceneMin, fit).y - floorY) < 0.000_001)
    }

    @Test("The scale follows the map's size on the table, so a house stays a house size")
    func scaleFollowsTheMap() throws {
        let projection = MapTableProjection(imageSize: CGSize(width: 1200, height: 800), rotatesLandscapeMap: false)
        let fit = try #require(TableSceneFit.make(
            sceneMin: SIMD3(0, 0, 0), sceneMax: SIMD3(10, 2.5, 5), footprint: CGRect(x: 0, y: 0, width: 1000, height: 500),
            projection: projection, floorY: floorY
        ))

        // 100 canvas pixels per meter.
        #expect(abs(fit.scale - 100 * projection.metersPerPoint) < 0.000_001)
    }

    @Test("A model that does not match the footprint's shape stays inside it")
    func fitsInsideTheFootprint() throws {
        let projection = MapTableProjection(imageSize: CGSize(width: 1200, height: 800), rotatesLandscapeMap: false)
        // The footprint is twice as wide as the model: the depth decides.
        let fit = try #require(TableSceneFit.make(
            sceneMin: SIMD3(0, 0, 0), sceneMax: SIMD3(5, 2, 5), footprint: CGRect(x: 0, y: 0, width: 1000, height: 500),
            projection: projection, floorY: floorY
        ))

        #expect(abs(fit.scale - 100 * projection.metersPerPoint) < 0.000_001)
        let center = projection.mapLocation(for: tablePoint(SIMD3(2.5, 0, 2.5), fit))
        #expect(abs(center.x - 500) < 0.5)
        #expect(abs(center.y - 250) < 0.5)
    }

    @Test("A model or a footprint without an extent cannot be fitted")
    func degenerateInputs() {
        let projection = MapTableProjection(imageSize: CGSize(width: 1200, height: 800), rotatesLandscapeMap: false)
        #expect(TableSceneFit.make(
            sceneMin: SIMD3(0, 0, 0), sceneMax: SIMD3(0, 2, 5), footprint: footprint, projection: projection, floorY: floorY
        ) == nil)
        #expect(TableSceneFit.make(
            sceneMin: SIMD3(0, 0, 0), sceneMax: SIMD3(5, 2, 5), footprint: .zero, projection: projection, floorY: floorY
        ) == nil)
        #expect(TableSceneFit.make(
            sceneMin: SIMD3(0, 0, 0), sceneMax: SIMD3(.infinity, 2, 5), footprint: footprint, projection: projection, floorY: floorY
        ) == nil)
    }

    @Test("The footprint is the area the room outlines cover, the whole canvas without rooms")
    func footprintOfOutlines() {
        let canvas = CGSize(width: 1200, height: 800)
        let outlines = [
            [CGPoint(x: 100, y: 100), CGPoint(x: 400, y: 100), CGPoint(x: 400, y: 300)],
            [CGPoint(x: 500, y: 250), CGPoint(x: 900, y: 600)],
        ]
        #expect(TableSceneFit.footprint(of: outlines, canvas: canvas) == CGRect(x: 100, y: 100, width: 800, height: 500))
        #expect(TableSceneFit.footprint(of: [], canvas: canvas) == CGRect(origin: .zero, size: canvas))
        // A single point has no area.
        #expect(TableSceneFit.footprint(of: [[CGPoint(x: 5, y: 5)]], canvas: canvas) == CGRect(origin: .zero, size: canvas))
    }
}
#endif
