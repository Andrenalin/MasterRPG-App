// @copyright André Trettin

import CoreRPG
import Foundation

extension WeatherModel {
    /// Deterministic identity of what players see of a Weather: its sky and storm settings and
    /// the version of the linked Photo (`0` without one). A reshow after an edit carries a new
    /// version, so the players' cached package is replaced. Name, tags and list position are
    /// deliberately not part of it. See CODE_AUDIT §5.7.
    ///
    /// The versions of the ambient and lightning Audio are `nil` without one: an optional that is
    /// `nil` is left out of the encoding, so a weather without sounds keeps the version it had
    /// before the sounds existed.
    func contentVersion(photoVersion: Int, ambientAudioVersion: Int? = nil, lightningAudioVersion: Int? = nil) -> Int {
        StableVersionDigest.digest(CanonicalWeatherContent(
            self,
            photoVersion: photoVersion,
            ambientAudioVersion: ambientAudioVersion,
            lightningAudioVersion: lightningAudioVersion
        ))
    }
}

private struct CanonicalWeatherContent: Codable, Sendable {
    let photoVersion: Int
    let ambientAudioVersion: Int?
    let lightningAudioVersion: Int?
    let time: Double
    let cloudThickness: Int
    let stormType: Int
    let rainAngle: Double
    let rainIntensity: Double
    let lightningFrequency: Double
    let lightningMaxBolts: Double
    let lightningForkProbability: Double

    @MainActor
    init(_ model: WeatherModel, photoVersion: Int, ambientAudioVersion: Int?, lightningAudioVersion: Int?) {
        // As the store keeps them, so every device digests the same values. See CODE_AUDIT_30 §5.19.
        self.photoVersion = photoVersion
        self.ambientAudioVersion = ambientAudioVersion
        self.lightningAudioVersion = lightningAudioVersion
        time = WeatherLimits.stored(model.time)
        cloudThickness = model.cloudThickness.rawValue
        stormType = model.stormType.rawValue
        rainAngle = WeatherLimits.stored(model.rainAngle)
        rainIntensity = WeatherLimits.stored(model.rainIntensity)
        lightningFrequency = WeatherLimits.stored(model.lightningFrequency)
        lightningMaxBolts = WeatherLimits.stored(model.lightningMaxBolts)
        lightningForkProbability = WeatherLimits.stored(model.lightningForkProbability)
    }
}
