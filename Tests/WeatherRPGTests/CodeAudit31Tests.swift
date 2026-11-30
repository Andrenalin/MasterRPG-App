// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import WeatherRPG

@MainActor
@Suite("Code audit 31: WeatherRPG bugs")
struct CodeAudit31WeatherBugTests {
    /// §5.42: a synced weather brings its stamp; this device adopts it instead of minting one.
    @Test("A synced weather change adopts the incoming stamp")
    func syncedChangeAdoptsStamp() throws {
        let local = try #require(WeatherModel.previewFixtures.first).copy()
        let remote = local.copy()
        remote.rainIntensity = local.rainIntensity == 80 ? 70 : 80
        remote.weatherUpdate_.wrappedValue = UUID()

        #expect(local.replace(with: remote))

        #expect(local.weatherUpdate_.wrappedValue == remote.weatherUpdate_.wrappedValue)
    }
}

/// CODE_AUDIT_31 §5.55: weather Lows.
@MainActor
@Suite("Code audit 31: weather Lows")
struct CodeAudit31WeatherLowTests {
    @Test("A flake that drifts out at the top comes back")
    func upwardSnowWraps() throws {
        let storm = Storm(type: .snow, direction: .zero, strength: 1)
        let drop = try #require(storm.drops.first)
        drop.y = -0.5
        storm.lastUpdate = Date(timeIntervalSince1970: 0)

        storm.update(date: Date(timeIntervalSince1970: 0.05), size: CGSize(width: 100, height: 100))

        #expect(drop.y > -0.21)
    }

    @Test("Interpolating a color with itself keeps it")
    func interpolationKeepsTheColorSpace() {
        let red = Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 1)

        let mixed = red.interpolated(to: red, amount: 0.5).getComponents()

        #expect(abs(mixed.red - 1) < 0.001)
        #expect(abs(mixed.green) < 0.001)
    }
}
#endif
