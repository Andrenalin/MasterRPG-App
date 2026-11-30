// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import WeatherRPG

// MARK: - §5 Bugs

@MainActor
@Suite("Code audit 30 – WeatherRPG bugs")
struct CodeAudit30WeatherTests {
    @Test("An edited weather and its copy reloaded from the store are the same weather (§5.19)")
    func reloadedCopyIsTheSame() {
        let edited = WeatherModel.empty(UUID())
        edited.time = 0.37
        edited.rainAngle = 12.3
        edited.rainIntensity = 433.1
        edited.lightningFrequency = 7.7
        edited.lightningForkProbability = 0.33
        // What Core Data hands back: every value went through a Float attribute.
        let reloaded = edited.copy()
        reloaded.time = Double(Float(edited.time))
        reloaded.rainAngle = Double(Float(edited.rainAngle))
        reloaded.rainIntensity = Double(Float(edited.rainIntensity))
        reloaded.lightningFrequency = Double(Float(edited.lightningFrequency))
        reloaded.lightningForkProbability = Double(Float(edited.lightningForkProbability))

        #expect(edited.isSame(reloaded))
        #expect(!edited.hasDifferentWeather(than: reloaded))
        #expect(edited.contentVersion(photoVersion: 0) == reloaded.contentVersion(photoVersion: 0), "the same wire version on every device")
    }

    @Test("A real weather edit is still a difference (§5.19)")
    func realEditStillDiffers() {
        let first = WeatherModel.empty(UUID())
        first.rainAngle = 12.3
        let second = first.copy()
        second.rainAngle = 12.4

        #expect(!first.isSame(second))
        #expect(first.hasDifferentWeather(than: second))
        #expect(first.contentVersion(photoVersion: 0) != second.contentVersion(photoVersion: 0))
    }
}

@Suite("Code audit 30 – Lightning")
struct CodeAudit30LightningTests {
    /// The points of every bolt after `seconds` drawn at `framesPerSecond`.
    private func bolts(framesPerSecond: Double, seconds: Double, spec: LightningBoltSpec) -> [[CGPoint]] {
        let lightning = Lightning(maximumBolts: 20, forkProbability: 60)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        lightning.lastUpdate = start
        lightning.strike(spec)
        let size = CGSize(width: 400, height: 100_000)
        lightning.update(date: start, in: size)
        let frames = Int((seconds * framesPerSecond).rounded())
        for frame in 1 ... frames {
            lightning.update(date: start.addingTimeInterval(Double(frame) / framesPerSecond), in: size)
        }
        return lightning.bolts.map(\.points)
    }

    @Test("A shared strike grows the same bolt at any frame rate (§5.48)")
    func sameBoltAtAnyFrameRate() {
        let spec = LightningBoltSpec(startFraction: 0.3, seed: 42)

        let at60 = bolts(framesPerSecond: 60, seconds: 0.5, spec: spec)
        let at30 = bolts(framesPerSecond: 30, seconds: 0.5, spec: spec)

        #expect(at60.count == at30.count)
        #expect(at60.map(\.count) == at30.map(\.count))
        let points60: [CGPoint] = at60.flatMap { $0 }
        let points30: [CGPoint] = at30.flatMap { $0 }
        let samePoints = zip(points60, points30).allSatisfy { (a: CGPoint, b: CGPoint) -> Bool in
            abs(a.x - b.x) < 0.001 && abs(a.y - b.y) < 0.001
        }
        #expect(samePoints)
    }
}

// MARK: - §8 SwiftUI / UI

#if os(iOS) || os(macOS) || os(visionOS)
import RealityKit

@MainActor
@Suite("Code audit 30 – WeatherRPG UI", .tags(.table3D))
struct CodeAudit30WeatherUITests {
    private static func configuration(reduceMotion: Bool) -> WeatherSceneConfiguration {
        WeatherSceneConfiguration(
            time: 0.5,
            cloudThickness: .regular,
            stormType: .none,
            rainAngle: 0,
            rainIntensity: 0,
            lightningFrequency: 0,
            lightningMaxBolts: 0,
            lightningForkProbability: 0,
            reduceMotion: reduceMotion,
            dimFlashingLights: false
        )
    }

    @Test("With Reduce Motion the 3D clouds stay and fade far less often, like the paused 2D clouds (§8.1)")
    func reduceMotionSlowsCloudFades() throws {
        let volume = WeatherVolume(width: 1, depth: 1.5, floorY: 0, height: 0.5)
        let moving = try #require(WeatherTableEffect.clouds(Self.configuration(reduceMotion: false), in: volume)
            .components[ParticleEmitterComponent.self])
        let still = try #require(WeatherTableEffect.clouds(Self.configuration(reduceMotion: true), in: volume)
            .components[ParticleEmitterComponent.self])

        #expect(still.speed == 0)
        #expect(still.mainEmitter.lifeSpan >= moving.mainEmitter.lifeSpan * 4,
                "a cloud that fades in and out every 24 s is motion too")
    }
}
#endif

#endif
