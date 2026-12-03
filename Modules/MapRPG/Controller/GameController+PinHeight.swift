// @copyright André Trettin

import CharacterRPG
import CoreRPG
import Foundation
import os.log

// The game master's reading of each pin's character height. See `PinHeightScale`.

extension GameController {
    /// Derives `heightScale` for every pin of the map from its character's Height entry and
    /// writes the changed ones. Only the game master can do this: a player has no access to the
    /// character, and the value reaches the players with the pin. A pin that cannot read a height
    /// (no character, no Height entry, a player's own character) gets `nil`, the standard height.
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
            guard let characterId = pin.characterId else { continue }
            let scale: Double?
            if let entry = valueGameControllable.gameEntry(matchingAny: CharacterHeight.entryNames, characterId: characterId) {
                let meters = CharacterHeight.meters(from: entry.value)
                scale = PinHeightScale.scale(heightMeters: meters, size: pin.size)
                Logger.pinHeight.debug("pin \(pin.name, privacy: .private): entry \(entry.name, privacy: .private) = \(entry.value, privacy: .private) -> \(meters.map { "\($0) m" } ?? "unreadable", privacy: .private), size \(pin.size.rawValue), scale \(scale.map { "\($0)" } ?? "standard", privacy: .private)")
            } else {
                scale = nil
                if let names = valueGameControllable.gameEntryNames(characterId: characterId) {
                    Logger.pinHeight.debug("pin \(pin.name, privacy: .private): no height entry among \(names.count) entries \(names.joined(separator: ", "), privacy: .private); looked for \(CharacterHeight.entryNames.joined(separator: ", "), privacy: .private)")
                } else {
                    Logger.pinHeight.debug("pin \(pin.name, privacy: .private): character \(characterId, privacy: .private) is not loaded")
                }
            }
            guard scale != pin.heightScale else { continue }
            if updatePinState(itemId: itemId, pinId: pin.id, mutation: { $0.heightScale = scale }) {
                changed = true
            }
        }
        return changed
    }
}

extension Logger {
    static let pinHeight = Logger(subsystem: Logger.subsystem, category: "PinHeight")
}
