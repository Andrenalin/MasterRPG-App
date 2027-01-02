// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG

/// The words of the generator's own sentences, in the language of the story: the plain texts it falls back to when no model wrote
/// them. The app's language is not the story's: a German story gets German sentences on an English phone. `String(localized:locale:)`
/// only formats, so the words are read from the `lproj` bundle of the language.
enum AdventureGeneratorLanguage {
    /// The words of `code` ("de"); English when the module has none for it.
    static func bundle(forCode code: String) -> Bundle {
        Bundle.module.languageBundle(forCode: code) ?? Bundle.module.languageBundle(forCode: "en") ?? .module
    }

    static func text(_ value: String.LocalizationValue, code: String) -> String {
        String(localized: value, bundle: bundle(forCode: code), locale: Locale(identifier: code))
    }
}

/// What a room of a Solo Game offers besides its fight: the writer's texts, and plain sentences where the model gave none.
enum AdventureRoomStoryAssembler {
    /// - Parameter sleepRoll: what is rolled to get past the creatures of a room to sleep in ("Stealth: hard"); `nil` for any
    ///   other room.
    static func actions(
        for room: AdventureResolvedRoom, written: AdventureRoomStoryResult.Room?, languageCode: String, sleepRoll: String? = nil
    ) -> CoMasterRoomActions {
        var actions = CoMasterRoomActions()
        let things = [room.loot, room.plot].filter { !$0.isEmpty }
        if let text = written?.search {
            actions.search = text
        } else if !things.isEmpty {
            let list = things.joined(separator: "; ")
            actions.search = AdventureGeneratorLanguage.text("You search the room and find: \(list).", code: languageCode)
        }
        if !room.creatures.isEmpty {
            actions.bodies = written?.bodies ?? AdventureGeneratorLanguage.text("You search the bodies and find nothing of use.", code: languageCode)
            if let listen = written?.listen {
                actions.listen = listen
            } else {
                let names = room.creatures.map(\.name).joined(separator: ", ")
                actions.listen = AdventureGeneratorLanguage.text("Behind the door you hear something move: \(names).", code: languageCode)
            }
        }
        if let sleepRoll, !room.creatures.isEmpty {
            // Whatever the writer heard moving: they sleep.
            actions.listen = AdventureGeneratorLanguage.text("Behind the door you hear slow breathing and snoring.", code: languageCode)
            actions.sleep = CoMasterRoomActions.Gamble(
                label: sleepRoll,
                success: AdventureGeneratorLanguage.text("They sleep on. Move quietly and they will not notice you.", code: languageCode),
                failure: AdventureGeneratorLanguage.text("A board creaks. They wake and reach for their weapons before you are ready.", code: languageCode)
            )
        }
        if let risk = written?.risk {
            actions.gamble = CoMasterRoomActions.Gamble(label: risk.label, success: risk.success, failure: risk.failure)
        }
        return actions
    }
}

#endif
