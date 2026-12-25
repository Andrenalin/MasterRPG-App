// @copyright André Trettin

import CharacterRPG
import CoreRPG
import Foundation
import os.log

// The game master's reading of each pin's character height. See `PinHeightScale`.

extension GameController {
    /// Derives `heightScale` for every pin of the map from its character's body height and
    /// writes the changed ones. Only the game master can do this: a player has no access to the
    /// character, and the value reaches the players with the pin.
    ///
    /// The body height may be a measure, a range ("155-210") or a size category word; a range and a
    /// category pick the pin's `heightRoll` in it, rolled once and kept. A pin without one (no
    /// character, or a character left at the default) rolls in the range of its own size category,
    /// and the size changer rolls again. `isHeightFixed` marks the pins whose character decides,
    /// which switches the size changer off.
    /// Idempotent, so it may run on every map sync. Returns whether a pin changed, which the
    /// caller broadcasts.
    ///
    /// Logs, per pin, what was read (debug level,
    /// gameplay content `.private`): `log stream --level debug --predicate 'category == "PinHeight"'`.
    @MainActor
    @discardableResult
    func refreshPinHeights(for itemId: UUID) -> Bool {
        guard let map = gameModel.itemData[itemId] as? MapModel else {
            Logger.pinHeight.debug("refreshPinHeights: map \(itemId, privacy: .private) is not in the game")
            return false
        }
        let valueGameControllable = root.characterRoot.valueGameControllable
        var changed = false
        for pin in map.mapPins {
            // The sight travels with the pin the same way: only the game master has the Character.
            if let characterId = pin.characterId, let vision = valueGameControllable.gameVision(characterId: characterId),
               vision != (pin.characterVision ?? .normal),
               updatePinState(itemId: itemId, pinId: pin.id, mutation: { $0.characterVision = vision }) {
                changed = true
            }
            var bodyHeight: String?
            if let characterId = pin.characterId {
                bodyHeight = valueGameControllable.gameBodyHeight(characterId: characterId)
                if bodyHeight == nil {
                    Logger.pinHeight.debug("pin \(pin.name, privacy: .private): character \(characterId, privacy: .private) is not loaded")
                }
            }
            let roll = pin.heightRoll ?? PinHeightRange.newRoll()
            let reading = PinHeightScale.resolve(bodyHeight: bodyHeight, size: pin.size, roll: roll)
            Logger.pinHeight.debug("pin \(pin.name, privacy: .private): body height \(bodyHeight ?? "none", privacy: .private) -> \(reading.meters) m, size \(pin.size.rawValue), roll \(roll), scale \(reading.scale), fixed \(reading.isFixed)")
            guard reading.scale != pin.heightScale || roll != pin.heightRoll || reading.isFixed != pin.isHeightFixed else { continue }
            let mutation: (inout MapPinModel) -> Void = {
                $0.heightScale = reading.scale
                $0.heightRoll = roll
                $0.isHeightFixed = reading.isFixed
            }
            if updatePinState(itemId: itemId, pinId: pin.id, mutation: mutation) {
                changed = true
            }
        }
        return changed
    }
}

extension Logger {
    static let pinHeight = Logger(subsystem: Logger.subsystem, category: "PinHeight")
}
