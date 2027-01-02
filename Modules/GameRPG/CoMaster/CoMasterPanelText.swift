// @copyright André Trettin

import AdventureRPG
import CoreRPG
import SwiftUI

/// The words of the panel, in the language of the story (`locale`, see `CoMasterStoryLanguage`): the story, the rooms and their
/// descriptions are written in the output language of the generator, so the buttons and notes around them follow it.
enum CoMasterPanelText {
    /// What the co-master is told besides the text of the step.
    static func note(of phase: CoMasterPhase, hasDoors: Bool, locale: Locale) -> String? {
        switch phase {
        case .reading, .arriving: nil
        case .foes(let names): text("Foes in the room: \(names.joined(separator: ", "))", locale)
        case .sleepers(let names): text("Asleep in the room: \(names.joined(separator: ", ")). The players roll to get past them.", locale)
        case .fight(let allDown):
            allDown
                ? text("The foes are down. The battle ends.", locale)
                : text("The players roll their attacks and tell you the damage. Enter it in the Battle Round.", locale)
        // A region or a village has no door to tap.
        case .exploring: hasDoors ? text("Where does the party go? Tap a door of the map or choose.", locale) : nil
        }
    }

    static func title(of choice: CoMasterChoice, locale: Locale) -> String {
        switch choice {
        case .enterMap: text("Enter the Map", locale)
        case .startBattle: text("Start Battle", locale)
        case .endBattle: text("End Battle", locale)
        case .stairs: text("Take the Stairs", locale)
        case .finish: text("Finish", locale)
        case .option(let option): option.label
        case .room(let exit): text("Go to \(exit.roomName)", locale)
        case .act(let action): title(of: action, locale: locale)
        case .check(_, let isSuccess, _), .risk(_, let isSuccess), .sneak(_, let isSuccess):
            isSuccess ? text("Success", locale) : text("Failure", locale)
        }
    }

    static func title(of action: CoMasterRoomAction, locale: Locale) -> String {
        switch action {
        case .search: text("Search the room", locale)
        case .bodies: text("Search the bodies", locale)
        case .gamble(let label): label
        case .listen(_, let roomName): text("Listen at the door to \(roomName)", locale)
        }
    }

    /// The heading of what the party heard at a door.
    static func listeningTitle(roomName: String, locale: Locale) -> String {
        text("Listening at the door to \(roomName)", locale)
    }

    static func message(of notice: CoMasterNotice, locale: Locale) -> String {
        switch notice {
        case .lockedByFoes(let name):
            name.isEmpty
                ? text("The way is blocked: foes are still alive in the room.", locale)
                : text("The way is blocked: foes are still alive in \(name).", locale)
        case .battleRunning: text("No one leaves a battle.", locale)
        case .doorNotNextToParty: text("That door is not in the room the party stands in.", locale)
        case .nothingBehind: text("Nothing lies behind that door.", locale)
        case .noStairs: text("The party does not stand in a staircase. Use a door.", locale)
        case .battleNotStarted: text("The battle could not be started.", locale)
        case .mapMissing: text("The Map of this step is missing. The story goes on without it.", locale)
        case .rollFirst: text("Roll first, then go on.", locale)
        }
    }

    /// What the host reads out of a room's text: its description, the first paragraph. The rest (what lies in it, the exits, the
    /// loot, the ceiling) is notes for the Map, and would push the story's buttons off the screen.
    static func description(ofRoomContent content: String) -> String {
        let first = content.components(separatedBy: "\n\n").first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func endTitle(locale: Locale) -> String { text("The End", locale) }

    static func endThanks(locale: Locale) -> String { text("Thank you for playing.", locale) }

    static func restartTitle(locale: Locale) -> String { text("Restart", locale) }

    /// The button of a Table the step links to: it opens the Table, where the host generates.
    static func rollTitle(table name: String, locale: Locale) -> String { text("Roll \(name)", locale) }

    /// `locale` only formats a string; the words come from the bundle of its language, so that one is looked up by hand. A
    /// language the module has no words for gets the module's own (the app's language).
    private static func text(_ value: String.LocalizationValue, _ locale: Locale) -> String {
        String(localized: value, bundle: bundle(for: locale), locale: locale)
    }

    private static func bundle(for locale: Locale) -> Bundle {
        locale.language.languageCode.flatMap { Bundle.module.languageBundle(forCode: $0.identifier) } ?? .module
    }
}
