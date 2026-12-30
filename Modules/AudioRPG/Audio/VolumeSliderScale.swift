// @copyright André Trettin

import Foundation

/// Maps a volume slider's position (`0...1`) to a player volume (`0...1`) and back.
///
/// The middle of the slider is the default volume, where a drag snaps in. Above it the slider is
/// linear, from the default volume up to full volume. Below it the volume falls off
/// logarithmically (evenly in decibels) down to silence, so the quiet levels of background
/// music get most of the slider's travel and can be set finely.
struct VolumeSliderScale: Equatable, Sendable {
    /// The volume at the middle of the slider.
    let defaultVolume: Double

    /// The slider position of the default volume.
    static let defaultPosition = 0.5
    /// How many decades of gain the lower half spans: 2 is about 40 dB below the default volume.
    static let lowerDecades = 2.0
    /// A drag this close to the default position lands on it, so the default volume is easy to set again.
    static let snapDistance = 0.015

    init(defaultVolume: Double) {
        self.defaultVolume = min(max(defaultVolume, 0.001), 0.999)
    }

    /// The player volume for a slider position.
    func volume(for position: Double) -> Double {
        let position = min(max(position, 0), 1)
        let middle = Self.defaultPosition
        if position >= middle {
            let fraction = (position - middle) / (1 - middle)
            return defaultVolume + fraction * (1 - defaultVolume)
        }
        // An exponential curve through (0, 0) and (middle, defaultVolume): even steps on the
        // slider are even steps in decibels, and the very bottom still reaches silence.
        let fraction = position / middle
        let range = pow(10, Self.lowerDecades) - 1
        return defaultVolume * (pow(10, Self.lowerDecades * fraction) - 1) / range
    }

    /// The slider position for a player volume, the inverse of `volume(for:)`.
    func position(for volume: Double) -> Double {
        let volume = min(max(volume, 0), 1)
        let middle = Self.defaultPosition
        if volume >= defaultVolume {
            return middle + (volume - defaultVolume) / (1 - defaultVolume) * (1 - middle)
        }
        let range = pow(10, Self.lowerDecades) - 1
        let fraction = log10(1 + volume / defaultVolume * range) / Self.lowerDecades
        return fraction * middle
    }

    /// The slider position a drag ends at: the default position when the drag is close to it.
    func snapped(_ position: Double) -> Double {
        abs(position - Self.defaultPosition) < Self.snapDistance ? Self.defaultPosition : position
    }
}
