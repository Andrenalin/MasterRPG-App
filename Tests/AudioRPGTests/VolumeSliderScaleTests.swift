// @copyright André Trettin

#if canImport(Testing)

import Foundation
import Testing

@testable import AudioRPG

struct VolumeSliderScaleTests {
    private let scale = VolumeSliderScale(defaultVolume: 0.25)

    @Test
    func endsAndMiddleMapToSilenceDefaultAndFull() {
        #expect(scale.volume(for: 0) == 0)
        #expect(scale.volume(for: VolumeSliderScale.defaultPosition) == 0.25)
        #expect(scale.volume(for: 1) == 1)
        #expect(scale.position(for: 0.25) == VolumeSliderScale.defaultPosition)
    }

    @Test
    func upperHalfIsLinearFromDefaultToFull() {
        #expect(abs(scale.volume(for: 0.75) - 0.625) < 1e-12)
        #expect(abs(scale.position(for: 0.625) - 0.75) < 1e-12)
    }

    @Test
    func lowerHalfIsEvenInDecibels() {
        // A quarter of the slider (half of the lower half) is about 20 dB below the default.
        let decibels = 20 * log10(scale.volume(for: 0.25) / 0.25)
        #expect(decibels < -20 && decibels > -21)
        // The lower half keeps most of its travel for quiet levels.
        #expect(scale.volume(for: 0.25) < 0.03)
    }

    @Test(arguments: [0.0, 0.001, 0.01, 0.1, 0.2, 0.25, 0.4, 0.8, 1.0])
    func positionIsTheInverseOfVolume(volume: Double) {
        #expect(abs(scale.volume(for: scale.position(for: volume)) - volume) < 1e-9)
    }

    @Test
    func volumeRisesWithThePosition() {
        let volumes = stride(from: 0.0, through: 1.0, by: 0.01).map(scale.volume(for:))
        #expect(zip(volumes, volumes.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test
    func dragsCloseToTheTickSnapToIt() {
        #expect(scale.snapped(0.51) == VolumeSliderScale.defaultPosition)
        #expect(scale.snapped(0.49) == VolumeSliderScale.defaultPosition)
        #expect(scale.snapped(0.55) == 0.55)
    }
}

#endif
