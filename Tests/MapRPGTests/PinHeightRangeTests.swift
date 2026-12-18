// @copyright André Trettin

import Foundation
import Testing

@testable import MapRPG

@Suite("Pin height range")
struct PinHeightRangeTests {
    @Test("The categories follow on from each other, tiny to colossal, without a gap")
    func tableIsContiguous() {
        let sizes = MapPinModel.MapPinSize.allCases.sorted { $0.rawValue < $1.rawValue }

        for (smaller, larger) in zip(sizes, sizes.dropFirst()) {
            #expect(PinHeightRange.range(for: smaller).upperBound == PinHeightRange.range(for: larger).lowerBound)
        }
        for size in sizes {
            let range = PinHeightRange.range(for: size)
            #expect(range.lowerBound < range.upperBound)
        }
    }

    @Test("A normal pin stands for a human, the standard figure of the 3D table")
    func normalHoldsHumans() {
        #expect(PinHeightRange.range(for: .normal).contains(PinHeightScale.referenceHeight))
    }

    @Test("A category word names its size", arguments: [
        ("Tiny", MapPinModel.MapPinSize.tiny),
        ("small", .small),
        ("Medium", .normal),
        ("  LARGE ", .large),
        ("Huge", .huge),
        ("Gargantuan", .colossal),
        ("Gigantic", .colossal),
        ("winzig", .tiny),
        ("Klein", .small),
        ("Mittel", .normal),
        ("Groß", .large),
        ("sehr groß", .huge),
        ("Gigantisch", .colossal),
        ("Large humanoid", .large)
    ])
    func names(text: String, expected: MapPinModel.MapPinSize) {
        #expect(PinHeightRange.size(named: text) == expected)
    }

    @Test("Other text names no size", arguments: ["", "tall", "175", "1.75 m"])
    func noName(text: String) {
        #expect(PinHeightRange.size(named: text) == nil)
    }

    @Test("A sheet value is a measure, a range or a category", arguments: [
        ("155-210", 1.55, 2.10),
        ("155 - 210 cm", 1.55, 2.10),
        ("1.8 m", 1.8, 1.8),
        ("Large", 2.1, 4),
        ("Gargantuan", 8, 16)
    ])
    func valueRange(text: String, low: Double, high: Double) throws {
        let range = try #require(PinHeightRange.range(from: text))
        #expect(abs(range.lowerBound - low) < 0.001)
        #expect(abs(range.upperBound - high) < 0.001)
    }

    @Test("Text that is neither a measure nor a category has no range", arguments: ["", "tall", "unknown"])
    func noRange(text: String) {
        #expect(PinHeightRange.range(from: text) == nil)
    }

    @Test("The roll picks a point of the range, and a bad roll stays inside it")
    func rollPicksPoint() {
        let range = 1.55...2.10

        #expect(PinHeightRange.meters(in: range, roll: 0) == 1.55)
        #expect(PinHeightRange.meters(in: range, roll: 1) == 2.10)
        #expect(abs(PinHeightRange.meters(in: range, roll: 0.5) - 1.825) < 1e-9)
        #expect(PinHeightRange.meters(in: range, roll: -3) == 1.55)
        #expect(PinHeightRange.meters(in: range, roll: 7) == 2.10)
        #expect(range.contains(PinHeightRange.meters(in: range, roll: .nan)))
        #expect(range.contains(PinHeightRange.meters(in: range, roll: .infinity)))
    }

    @Test("A single measure is the same height at every roll")
    func singleMeasure() {
        let range = 1.8...1.8

        #expect(PinHeightRange.meters(in: range, roll: 0.1) == 1.8)
        #expect(PinHeightRange.meters(in: range, roll: 0.9) == 1.8)
    }

    @Test("New rolls differ and stay within 0...1")
    func newRolls() {
        let rolls = (0..<50).map { _ in PinHeightRange.newRoll() }

        #expect(rolls.allSatisfy { (0...1).contains($0) })
        #expect(Set(rolls).count > 1)
    }
}
