// @copyright André Trettin

import CoreRPG
import Foundation

/// A value picked in one of the menus of a pin's action popover.
public enum MapPinSetting: Hashable, Sendable {
    case size(MapPinModel.MapPinSize)
    case light(MapPinLight)
    case sight(CharacterVision)
}

extension MapPinModel.MapPinSize {
    /// Named like the creature size of the same rank.
    var title: LocalizedStringResource {
        (CreatureSize(rawValue: rawValue) ?? .normal).title
    }
}

extension MapPinModel {
    /// Whether picking `setting` changes the pin. The size is refused for a pin whose character's body height decides how tall
    /// it is.
    func canApply(_ setting: MapPinSetting) -> Bool {
        switch setting {
        case let .size(size): !isHeightFixed && self.size != size
        case let .light(light): lightMeters != light.meters
        case let .sight(vision): sight != vision
        }
    }

    /// Takes over what was picked. A new size rolls the height again in the range of that size; picking the Character's own
    /// sight leaves the pin to follow its Character.
    mutating func apply(_ setting: MapPinSetting) {
        guard canApply(setting) else { return }
        switch setting {
        case let .size(size):
            self.size = size
            heightRoll = PinHeightRange.newRoll()
        case let .light(light):
            lightRadius = light.meters
        case let .sight(vision):
            self.vision = vision == (characterVision ?? .normal) ? nil : vision
        }
    }
}
