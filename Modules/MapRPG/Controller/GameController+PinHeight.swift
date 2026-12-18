// @copyright André Trettin

import CharacterRPG
import CoreRPG
import Foundation
import os.log

// The game master's reading of each pin's character height. See `PinHeightScale`.

extension GameController {
    /// Derives `heightScale` for every pin of the map from its character's Height entry and
    /// writes the changed ones. Only the game master can do this: a player has no access to the
    /// character, and the value reaches the players with the pin.
    ///
    /// The entry may be a measure, a range ("155-210") or a size category word; a range and a
    /// category pick the pin's `heightRoll` in it, rolled once and kept. A pin without a readable
    /// entry (no character, no entry, a player's own character) rolls in the range of its own
    /// size category, and the size changer rolls again. `isHeightFixed` marks the pins whose
    /// entry decides, which switches the size changer off.
    /// Idempotent, so it may run on every map sync. Returns whether a pin changed, which the
    /// caller broadcasts.
    ///
    /// Logs, per pin with a character, what was read and why a height was not found (debug level,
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
            var entryValue: String?
            if let characterId = pin.characterId {
                if let entry = valueGameControllable.gameEntry(matchingAny: CharacterHeight.entryNames, characterId: characterId) {
                    entryValue = entry.value
                } else if let names = valueGameControllable.gameEntryNames(characterId: characterId) {
                    Logger.pinHeight.debug("pin \(pin.name, privacy: .private): no height entry among \(names.count) entries \(names.joined(separator: ", "), privacy: .private); looked for \(CharacterHeight.entryNames.joined(separator: ", "), privacy: .private)")
                } else {
                    Logger.pinHeight.debug("pin \(pin.name, privacy: .private): character \(characterId, privacy: .private) is not loaded")
                }
            }
            let roll = pin.heightRoll ?? PinHeightRange.newRoll()
            let reading = PinHeightScale.resolve(entryValue: entryValue, size: pin.size, roll: roll)
            Logger.pinHeight.debug("pin \(pin.name, privacy: .private): entry \(entryValue ?? "none", privacy: .private) -> \(reading.meters) m, size \(pin.size.rawValue), roll \(roll), scale \(reading.scale), fixed \(reading.isFixed)")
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
