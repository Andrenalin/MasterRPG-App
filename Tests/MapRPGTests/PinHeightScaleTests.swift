// @copyright André Trettin

import Foundation
import Testing

@testable import MapRPG

@Suite("Pin height scale")
struct PinHeightScaleTests {
    @Test("A human at the reference height gets the scale 1, not none: the height is known")
    func humanIsOne() throws {
        let scale = try #require(PinHeightScale.scale(heightMeters: 1.75, size: .normal))

        #expect(abs(scale - 1) < 1e-9)
    }

    @Test("A dwarf of the same size category is shorter, a giant taller")
    func dwarfAndGiant() throws {
        let dwarf = try #require(PinHeightScale.scale(heightMeters: 1.3, size: .normal))
        let tall = try #require(PinHeightScale.scale(heightMeters: 2.2, size: .normal))

        #expect(abs(dwarf - 1.3 / 1.75) < 1e-9)
        #expect(tall > 1)
    }

    @Test("The size category is not counted twice")
    func sizeIsDividedOut() {
        // A 3.5 m figure on a huge token (2x a normal one) is the standard standee of that token.
        let standard = PinHeightScale.scale(heightMeters: 3.5, size: .huge)
        #expect(standard.map { abs($0 - 1) < 1e-9 } == true)
        // A 1.75 m human on a huge token would be a far smaller standee than the token implies.
        let small = PinHeightScale.scale(heightMeters: 1.75, size: .huge)
        #expect(small != nil)
        #expect(small.map { $0 < 1 } == true)
    }

    @Test("Dwarfs of 125 to 138 cm get nearly the same scale")
    func dwarfsAreAlike() throws {
        let scales = try [1.25, 1.35, 1.38].map { try #require(PinHeightScale.scale(heightMeters: $0, size: .normal)) }

        #expect(scales.max()! - scales.min()! < 0.08)
        #expect(scales.allSatisfy { $0 < 0.8 })
    }

    @Test("The scale is clamped")
    func clamped() {
        #expect(PinHeightScale.scale(heightMeters: 0.1, size: .normal) == PinHeightScale.limits.lowerBound)
        #expect(PinHeightScale.scale(heightMeters: 50, size: .normal) == PinHeightScale.limits.upperBound)
    }

    @Test("No height, or an invalid one, gives no scale", arguments: [nil, 0, -1, Double.nan, Double.infinity] as [Double?])
    func missingHeight(height: Double?) {
        #expect(PinHeightScale.scale(heightMeters: height, size: .normal) == nil)
    }

    @Test("A pin without a scale decodes from data that has none, and a scale round-trips")
    func pinCodable() throws {
        var pin = MapPinModel(id: UUID(), name: "Gimli")
        let plain = try JSONDecoder().decode(MapPinModel.self, from: JSONEncoder().encode(pin))
        #expect(plain.heightScale == nil)

        pin.heightScale = 0.74
        let scaled = try JSONDecoder().decode(MapPinModel.self, from: JSONEncoder().encode(pin))
        #expect(scaled.heightScale == 0.74)
    }
}
