// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import WeatherRPG

/// A weather's version decides whether players get it again, so it has a value written down: change it only on purpose.
@Suite("Golden weather version values")
@MainActor
struct GoldenWeatherVersionTests {
    @Test("The content version of a weather is the same in every build, with and without sounds")
    func version() {
        let weather = WeatherModel.empty(UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)))
        weather.name = "Storm"

        #expect(weather.contentVersion(photoVersion: 3) == -9_195_222_237_043_990_197)
        #expect(weather.contentVersion(photoVersion: 3, ambientAudioVersion: 4, lightningAudioVersion: 5) == -7_929_243_724_892_958_010)
    }
}
