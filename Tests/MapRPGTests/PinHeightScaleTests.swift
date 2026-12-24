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
        #expect(plain.heightRoll == nil)
        #expect(!plain.isHeightFixed)

        pin.heightScale = 0.74
        pin.heightRoll = 0.25
        pin.isHeightFixed = true
        let scaled = try JSONDecoder().decode(MapPinModel.self, from: JSONEncoder().encode(pin))
        #expect(scaled.heightScale == 0.74)
        #expect(scaled.heightRoll == 0.25)
        #expect(scaled.isHeightFixed)
    }

    @Test("A body height range gives a height inside it, at the roll")
    func rangeEntry() {
        let low = PinHeightScale.resolve(bodyHeight: "155-210", size: .normal, roll: 0)
        let high = PinHeightScale.resolve(bodyHeight: "155-210", size: .normal, roll: 1)
        let middle = PinHeightScale.resolve(bodyHeight: "155-210", size: .normal, roll: 0.5)

        #expect(abs(low.meters - 1.55) < 1e-9)
        #expect(abs(high.meters - 2.10) < 1e-9)
        #expect(abs(middle.meters - 1.825) < 1e-9)
        #expect(low.scale < middle.scale && middle.scale < high.scale)
        #expect(low.isFixed && middle.isFixed && high.isFixed)
    }

    @Test("A single measure ignores the roll")
    func measureEntry() {
        let first = PinHeightScale.resolve(bodyHeight: "1.3 m", size: .normal, roll: 0.1)
        let second = PinHeightScale.resolve(bodyHeight: "1.3 m", size: .normal, roll: 0.9)

        #expect(first == second)
        #expect(first.isFixed)
        #expect(abs(first.scale - 1.3 / 1.75) < 1e-9)
    }

    @Test("A category gives a height of that category, whatever the pin's own size")
    func categoryEntry() {
        let reading = PinHeightScale.resolve(bodyHeight: "Large", size: .normal, roll: 0.5)

        #expect(PinHeightRange.range(for: .large).contains(reading.meters))
        #expect(reading.scale > 1)
        #expect(reading.isFixed)
    }

    @Test("Without a character the pin's own category gives the height, and the size changer stays on")
    func noEntry() {
        for size in MapPinModel.MapPinSize.allCases {
            let reading = PinHeightScale.resolve(bodyHeight: nil, size: size, roll: 0.5)

            #expect(PinHeightRange.range(for: size).contains(reading.meters))
            #expect(!reading.isFixed)
        }
    }

    @Test("An unreadable body height falls back to the pin's category")
    func unreadableEntry() {
        let reading = PinHeightScale.resolve(bodyHeight: "tall", size: .huge, roll: 0.5)

        #expect(PinHeightRange.range(for: .huge).contains(reading.meters))
        #expect(!reading.isFixed)
    }

    @Test("Another roll in the same category gives another height, so two goblins differ")
    func rollsDiffer() {
        let short = PinHeightScale.resolve(bodyHeight: nil, size: .small, roll: 0.1)
        let tall = PinHeightScale.resolve(bodyHeight: nil, size: .small, roll: 0.9)

        #expect(short.meters < tall.meters)
        #expect(short.scale < tall.scale)
    }

    @Test("A larger category stands taller at the same roll")
    func largerCategoryIsTaller() {
        let heights = MapPinModel.MapPinSize.allCases
            .sorted { $0.rawValue < $1.rawValue }
            .map { PinHeightScale.resolve(bodyHeight: nil, size: $0, roll: 0.5).meters }

        #expect(heights == heights.sorted())
        #expect(Set(heights).count == heights.count)
    }

    @Test("A body height left at the default, the normal size, follows the pin's size", arguments: ["140-210", "140 - 210 cm", "1.4-2.1 m"])
    func defaultBodyHeight(value: String) {
        let normal = PinHeightScale.resolve(bodyHeight: value, size: .normal, roll: 0.9)
        let huge = PinHeightScale.resolve(bodyHeight: value, size: .huge, roll: 0.5)

        #expect(PinHeightRange.range(for: .normal).contains(normal.meters))
        #expect(!normal.isFixed)
        #expect(PinHeightRange.range(for: .huge).contains(huge.meters))
        #expect(!huge.isFixed)
    }
}
