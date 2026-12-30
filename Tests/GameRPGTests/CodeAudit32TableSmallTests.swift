// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing
import WeatherRPG

@testable import MapRPG

@MainActor
@Suite("Code audit 32, small 3D table findings", .tags(.table3D))
struct CodeAudit32TableSmallTests {
    @Test("A turned building still counts in its corners, and not beside them")
    func turnedBuilding() {
        let canvas = CGSize(width: 1000, height: 1000)
        let building = MapTerrainBuilding(
            x: 0.5, y: 0.5, width: 0.2, depth: 0.1, angle: .pi / 4, height: 0.1, roof: 0, wallColor: 0, roofColor: 0
        )

        for corner in building.footprint(canvas: canvas) {
            // Just inside the corner: the quick check by distance must not cut it off.
            let point = CGPoint(x: 500 + (corner.x - 500) * 0.98, y: 500 + (corner.y - 500) * 0.98)
            #expect(building.contains(point, canvas: canvas))
        }
        #expect(!building.contains(CGPoint(x: 600, y: 500), canvas: canvas))
        #expect(!building.contains(CGPoint(x: 900, y: 900), canvas: canvas))
    }

    #if !os(tvOS)
        @Test("An edit of the shown weather changes what the table compares")
        func weatherContent() {
            let weather = WeatherModel(
                id: UUID(), name: "Rain", description: "", tags: [], time: 12, cloudThickness: .none, stormType: .rain,
                rainAngle: 0, rainIntensity: 0, lightningFrequency: 0, lightningMaxBolts: 0, lightningForkProbability: 0,
                photoId: nil
            )
            let before = WeatherSceneContent(weather)

            #expect(WeatherSceneContent(weather) == before)
            weather.rainIntensity = 1
            #expect(WeatherSceneContent(weather) != before)
        }
    #endif
}
